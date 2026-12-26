package centralauth

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestAuditCenterFilteringAndPagination(t *testing.T) {
	s,accounts:=testStore(t)
	ctx:=context.Background()
	testBootstrap(t,s,accounts)
	now:=time.Now().UTC().Format(time.RFC3339Nano)
	for i,action:=range []string{"user_created","login_failed","user_created"} {
		if _,err:=s.db.ExecContext(ctx,`INSERT INTO central_audit(occurred_at,user_id,username,role,source_ip,action,resource,result_code) VALUES(?,NULL,?,'unknown','127.0.0.1',?,?,?)`,now,"repair1",action,"test-resource",[]int{201,401,201}[i]); err!=nil { t.Fatal(err) }
	}
	result:=201
	filters:=auditQuery{username:"repair",action:"user_created",result:&result}
	first,total,err:=s.queryAudit(ctx,filters,1,0)
	if err!=nil { t.Fatal(err) }
	if total!=2 || len(first)!=1 { t.Fatalf("expected first page 1 of 2, got len=%d total=%d",len(first),total) }
	second,total,err:=s.queryAudit(ctx,filters,1,1)
	if err!=nil { t.Fatal(err) }
	if total!=2 || len(second)!=1 || first[0]["id"]==second[0]["id"] { t.Fatalf("pagination repeated or omitted records: first=%#v second=%#v",first,second) }
}

func TestAuditCenterDateRangeValidation(t *testing.T) {
	req:=httptest.NewRequest(http.MethodGet,"/api/central/audit?since=2026-12-01&until=2026-12-02",nil)
	f,err:=parseAuditQuery(req)
	if err!=nil || f.since=="" || f.until=="" { t.Fatalf("valid date range rejected: %#v %v",f,err) }
	bad:=httptest.NewRequest(http.MethodGet,"/api/central/audit?since=2026-12-03&until=2026-12-02",nil)
	if _,err:=parseAuditQuery(bad); err==nil { t.Fatal("reversed date range accepted") }
	invalid:=httptest.NewRequest(http.MethodGet,"/api/central/audit?since=not-a-date",nil)
	if _,err:=parseAuditQuery(invalid); err==nil { t.Fatal("invalid date accepted") }
}

func TestAuditCenterEndpointSuperAdminOnlyAndExportAudited(t *testing.T) {
	s,accounts:=testStore(t)
	ctx:=context.Background()
	testBootstrap(t,s,accounts)
	adminToken,_,err:=s.Login(ctx,"rootadmin",accounts[0].Password)
	if err!=nil { t.Fatal(err) }
	userToken,_,err:=s.Login(ctx,"repair1",accounts[1].Password)
	if err!=nil { t.Fatal(err) }
	h:=NewHandler(s,"setup-secret")
	router:=h.Middleware(h)
	call:=func(token,path string)*httptest.ResponseRecorder {
		req:=httptest.NewRequest(http.MethodGet,path,nil)
		req.Header.Set("Authorization","Bearer "+token)
		rec:=httptest.NewRecorder()
		router.ServeHTTP(rec,req)
		return rec
	}
	if rec:=call(userToken,"/api/central/audit?limit=10"); rec.Code!=http.StatusForbidden { t.Fatalf("regular user audit status=%d",rec.Code) }
	if rec:=call(adminToken,"/api/central/audit?limit=10&offset=0"); rec.Code!=http.StatusOK || !strings.Contains(rec.Body.String(),"\"total\"") { t.Fatalf("paginated audit response: status=%d body=%s",rec.Code,rec.Body.String()) }
	if rec:=call(adminToken,"/api/central/audit?format=csv&action=login"); rec.Code!=http.StatusOK || !strings.Contains(rec.Header().Get("Content-Type"),"text/csv") { t.Fatalf("CSV export failed: status=%d body=%s",rec.Code,rec.Body.String()) }
	var n int
	if err:=s.db.QueryRowContext(context.Background(),"SELECT COUNT(*) FROM central_audit WHERE action='audit_export'").Scan(&n); err!=nil { t.Fatal(err) }
	if n!=1 { t.Fatalf("expected one audited export event, got %d",n) }
}

func TestAuditCSVFormulaInjectionIsNeutralized(t *testing.T) {
	for _,value:=range []string{"=1+1","+SUM(A1:A2)","-2+3","@cmd","\t=1","\r=1","  =1","\n=1"} {
		got:=safeAuditCSVCell(value)
		if !strings.HasPrefix(got,"'") { t.Fatalf("CSV formula cell was not neutralized: %q -> %q",value,got) }
	}
	if got:=safeAuditCSVCell("ordinary text"); got!="ordinary text" { t.Fatalf("ordinary cell changed: %q",got) }
}
