package centralauth

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestActiveSessionInventoryAndTargetedRevocation(t *testing.T) {
	s,accounts:=testStore(t)
	ctx:=context.Background()
	testBootstrap(t,s,accounts)
	adminToken,_,err:=s.Login(ctx,"rootadmin",accounts[0].Password)
	if err!=nil { t.Fatal(err) }
	userToken,_,err:=s.Login(ctx,"repair1",accounts[1].Password)
	if err!=nil { t.Fatal(err) }
	secondUserToken,_,err:=s.Login(ctx,"repair1",accounts[1].Password)
	if err!=nil { t.Fatal(err) }

	sessions,total,err:=s.ListActiveSessions(ctx,adminToken,100,0)
	if err!=nil { t.Fatal(err) }
	if total!=3 || len(sessions)!=3 { t.Fatalf("expected three active sessions, got total=%d len=%d",total,len(sessions)) }
	var adminCurrent bool
	for _,session:=range sessions {
		if session.Username=="rootadmin" { adminCurrent=session.Current }
	}
	// Identify the exact token under test, rather than relying on timestamp
	// ordering between two sessions created in the same clock tick.
	userSessions,_,err:=s.ListActiveSessions(ctx,userToken,100,0)
	if err!=nil { t.Fatal(err) }
	var targetID int64
	for _,session:=range userSessions {
		if session.Username=="repair1" && session.Current { targetID=session.ID }
	}
	if targetID<=0 || !adminCurrent { t.Fatalf("session identity/current marker missing: %#v",sessions) }

	h:=NewHandler(s,"setup-secret")
	router:=h.Middleware(h)
	call:=func(method,path,token string)*httptest.ResponseRecorder {
		req:=httptest.NewRequest(method,path,nil)
		req.Header.Set("Authorization","Bearer "+token)
		rec:=httptest.NewRecorder()
		router.ServeHTTP(rec,req)
		return rec
	}
	if rec:=call(http.MethodGet,"/api/central/sessions",userToken); rec.Code!=http.StatusForbidden {
		t.Fatalf("regular user session inventory status=%d",rec.Code)
	}
	rec:=call(http.MethodGet,"/api/central/sessions?limit=100&offset=0",adminToken)
	if rec.Code!=http.StatusOK { t.Fatalf("Super Admin session inventory status=%d body=%s",rec.Code,rec.Body.String()) }
	if strings.Contains(rec.Body.String(),userToken) || strings.Contains(rec.Body.String(),"token_hash") {
		t.Fatal("session inventory exposed token material")
	}
	var payload struct { Sessions []activeSession `json:"sessions"`; Total int `json:"total"` }
	if err:=json.Unmarshal(rec.Body.Bytes(),&payload); err!=nil { t.Fatal(err) }
	if payload.Total!=3 || len(payload.Sessions)!=3 { t.Fatalf("unexpected inventory payload: %#v",payload) }

	if rec:=call(http.MethodDelete,fmt.Sprintf("/api/central/sessions/%d",targetID),adminToken); rec.Code!=http.StatusOK {
		t.Fatalf("targeted revoke status=%d body=%s",rec.Code,rec.Body.String())
	}
	if _,err:=s.Authenticate(ctx,userToken); err==nil { t.Fatal("targeted revoked session still authenticates") }
	if _,err:=s.Authenticate(ctx,secondUserToken); err!=nil { t.Fatalf("targeted revoke affected a different session: %v",err) }
}

func TestRevokeAllUserSessionsIsSuperAdminOnlyAndAudited(t *testing.T) {
	s,accounts:=testStore(t)
	ctx:=context.Background()
	testBootstrap(t,s,accounts)
	adminToken,_,err:=s.Login(ctx,"rootadmin",accounts[0].Password)
	if err!=nil { t.Fatal(err) }
	userToken,_,err:=s.Login(ctx,"repair1",accounts[1].Password)
	if err!=nil { t.Fatal(err) }
	_,_,err=s.Login(ctx,"repair1",accounts[1].Password)
	if err!=nil { t.Fatal(err) }
	userID,err:=s.dbUserID(ctx,"repair1")
	if err!=nil { t.Fatal(err) }

	h:=NewHandler(s,"setup-secret")
	router:=h.Middleware(h)
	call:=func(token string)*httptest.ResponseRecorder {
		req:=httptest.NewRequest(http.MethodPost,fmt.Sprintf("/api/central/users/%d/sessions/revoke-all",userID),nil)
		req.Header.Set("Authorization","Bearer "+token)
		rec:=httptest.NewRecorder()
		router.ServeHTTP(rec,req)
		return rec
	}
	if rec:=call(userToken); rec.Code!=http.StatusForbidden { t.Fatalf("regular user revoke-all status=%d",rec.Code) }
	rec:=call(adminToken)
	if rec.Code!=http.StatusOK || !strings.Contains(rec.Body.String(),"\"count\":2") {
		t.Fatalf("Super Admin revoke-all response: status=%d body=%s",rec.Code,rec.Body.String())
	}
	if _,err:=s.Authenticate(ctx,userToken); err==nil { t.Fatal("revoke-all left a user session active") }
	var events int
	if err:=s.db.QueryRowContext(ctx,"SELECT COUNT(*) FROM central_audit WHERE action='user_sessions_revoked'").Scan(&events); err!=nil { t.Fatal(err) }
	if events!=1 { t.Fatalf("expected one audited revoke-all event, got %d",events) }
}

func TestConcurrentSessionSecurityAndACLReadsWithFiftyWorkers(t *testing.T) {
	s,accounts:=testStore(t)
	ctx:=context.Background()
	testBootstrap(t,s,accounts)
	userID,err:=s.dbUserID(ctx,"repair1")
	if err!=nil { t.Fatal(err) }
	now:=time.Now().UTC()
	for i:=0;i<50;i++ {
		hash:=[]byte(fmt.Sprintf("synthetic-session-hash-%03d",i))
		_,err:=s.db.ExecContext(ctx,"INSERT INTO central_sessions(token_hash,user_id,created_at,expires_at,revoked) VALUES(?,?,?,?,0)",hash,userID,now.Format(time.RFC3339Nano),now.Add(time.Hour).Format(time.RFC3339Nano))
		if err!=nil { t.Fatal(err) }
	}
	errs:=make(chan error,50)
	var wg sync.WaitGroup
	for i:=0;i<50;i++ {
		wg.Add(1)
		go func(){
			defer wg.Done()
			sessions,total,err:=s.ListActiveSessions(ctx,"",100,0)
			if err!=nil { errs<-err; return }
			if total!=50 || len(sessions)!=50 { errs<-fmt.Errorf("session inventory returned total=%d len=%d",total,len(sessions)); return }
			if _,err:=s.SecuritySummary(ctx); err!=nil { errs<-err; return }
			decision,err:=s.EvaluateVaultAccess(ctx,userID,"Dell/Latitude/board.brd","delete")
			if err!=nil { errs<-err; return }
			if decision.Allowed { errs<-fmt.Errorf("default-deny ACL unexpectedly allowed an unmatched path"); return }
		}()
	}
	wg.Wait()
	close(errs)
	for err:=range errs { t.Error(err) }
}

func TestFiftyConcurrentAuthenticatedHTTPClientsCanReadAdminTelemetry(t *testing.T) {
	s,accounts:=testStore(t)
	ctx:=context.Background()
	testBootstrap(t,s,accounts)
	adminID,err:=s.dbUserID(ctx,"rootadmin")
	if err!=nil { t.Fatal(err) }
	now:=time.Now().UTC()
	tokens:=make([]string,50)
	for i:=range tokens {
		tokens[i]=fmt.Sprintf("synthetic-admin-client-token-%03d",i)
		digest:=sha256.Sum256([]byte(tokens[i]))
		_,err:=s.db.ExecContext(ctx,"INSERT INTO central_sessions(token_hash,user_id,created_at,expires_at,revoked) VALUES(?,?,?,?,0)",digest[:],adminID,now.Format(time.RFC3339Nano),now.Add(time.Hour).Format(time.RFC3339Nano))
		if err!=nil { t.Fatal(err) }
	}
	h:=NewHandler(s,"setup-secret")
	server:=httptest.NewServer(h.Middleware(h))
	defer server.Close()
	client:=server.Client()
	endpoints:=[]string{"/api/central/sessions?limit=100","/api/central/security","/api/central/audit?limit=50"}
	errs:=make(chan error,len(tokens))
	var wg sync.WaitGroup
	for i,token:=range tokens {
		wg.Add(1)
		go func(i int,token,path string){
			defer wg.Done()
			req,err:=http.NewRequest(http.MethodGet,server.URL+path,nil)
			if err!=nil { errs<-err; return }
			req.Header.Set("Authorization","Bearer "+token)
			resp,err:=client.Do(req)
			if err!=nil { errs<-err; return }
			_,copyErr:=io.Copy(io.Discard,resp.Body)
			closeErr:=resp.Body.Close()
			if copyErr!=nil { errs<-copyErr; return }
			if closeErr!=nil { errs<-closeErr; return }
			if resp.StatusCode!=http.StatusOK { errs<-fmt.Errorf("client %d GET %s returned %d",i,path,resp.StatusCode) }
		}(i,token,endpoints[i%len(endpoints)])
	}
	wg.Wait()
	close(errs)
	for err:=range errs { t.Error(err) }
}
