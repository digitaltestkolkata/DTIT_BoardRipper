package centralauth

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestSecuritySummaryUsesAuditedTelemetryAndLabelsUnsupportedControls(t *testing.T) {
	s,accounts:=testStore(t)
	ctx:=context.Background()
	testBootstrap(t,s,accounts)
	now:=time.Now().UTC().Format(time.RFC3339Nano)
	events:=[]struct{username,action,resource string; code int}{
		{"repair1","login_failed","/api/central/login",401},
		{"repair1","access_denied","GET /api/central/sessions",403},
		{"rootadmin","user_created","user:9",201},
	}
	for _,event:=range events {
		if _,err:=s.db.ExecContext(ctx,`INSERT INTO central_audit(occurred_at,user_id,username,role,source_ip,action,resource,result_code) VALUES(?,NULL,?,'user','127.0.0.1',?,?,?)`,now,event.username,event.action,event.resource,event.code); err!=nil { t.Fatal(err) }
	}
	summary,err:=s.SecuritySummary(ctx)
	if err!=nil { t.Fatal(err) }
	metrics:=summary["metrics"].(map[string]any)
	if metrics["login_failures"]!=int64(1) || metrics["access_denials"]!=int64(1) || metrics["privileged_changes"]!=int64(1) {
		t.Fatalf("unexpected security metrics: %#v",metrics)
	}
	policies:=summary["policies"].(map[string]any)
	if policies["mfa_status"]!="not_implemented" || policies["mfa_enforced"]!=false || policies["login_throttle_storage"]!="in_memory_only" {
		t.Fatalf("security controls were overstated: %#v",policies)
	}
}

func TestSecurityCenterEndpointIsSuperAdminOnly(t *testing.T) {
	s,accounts:=testStore(t)
	ctx:=context.Background()
	testBootstrap(t,s,accounts)
	adminToken,_,err:=s.Login(ctx,"rootadmin",accounts[0].Password)
	if err!=nil { t.Fatal(err) }
	userToken,_,err:=s.Login(ctx,"repair1",accounts[1].Password)
	if err!=nil { t.Fatal(err) }
	router:=NewHandler(s,"setup-secret").Middleware(NewHandler(s,"setup-secret"))
	call:=func(token string)*httptest.ResponseRecorder {
		req:=httptest.NewRequest(http.MethodGet,"/api/central/security",nil)
		req.Header.Set("Authorization","Bearer "+token)
		rec:=httptest.NewRecorder()
		router.ServeHTTP(rec,req)
		return rec
	}
	if rec:=call(userToken); rec.Code!=http.StatusForbidden { t.Fatalf("regular user security summary status=%d",rec.Code) }
	rec:=call(adminToken)
	if rec.Code!=http.StatusOK { t.Fatalf("Super Admin security summary status=%d body=%s",rec.Code,rec.Body.String()) }
	var payload map[string]any
	if err:=json.Unmarshal(rec.Body.Bytes(),&payload); err!=nil { t.Fatal(err) }
	if !strings.Contains(rec.Body.String(),"\"mfa_status\":\"not_implemented\"") { t.Fatal("MFA readiness was not labelled accurately") }
}
