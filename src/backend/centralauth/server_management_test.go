package centralauth

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestServerManagementSummaryDoesNotInventExternalHealth(t *testing.T) {
	s,accounts:=testStore(t)
	ctx:=context.Background()
	testBootstrap(t,s,accounts)
	// Bootstrap above installs a valid signed test entitlement. Remove it
	// explicitly to exercise the unknown/missing-entitlement branch.
	if _,err:=s.db.ExecContext(ctx,"DELETE FROM central_entitlement WHERE id=1"); err!=nil { t.Fatal(err) }
	summary,err:=s.ServerManagementSummary(ctx)
	if err!=nil { t.Fatal(err) }
	central:=summary["central_service"].(map[string]any)
	database:=summary["database"].(map[string]any)
	probes:=summary["external_service_probes"].(map[string]any)
	entitlement:=summary["license_entitlement"].(map[string]any)
	if central["status"]!="available" || central["configured"]!=true { t.Fatalf("unexpected Central status: %#v",central) }
	if database["status"]!="available" { t.Fatalf("unexpected database status: %#v",database) }
	if probes["license_api"]!="unknown" || probes["tls_identity"]!="unknown" || probes["network_binding"]!="unknown" {
		t.Fatalf("external service status was inferred without a probe: %#v",probes)
	}
	if entitlement["status"]!="unknown" { t.Fatalf("missing entitlement must remain unknown: %#v",entitlement) }
}

func TestServerManagementEndpointIsSuperAdminOnly(t *testing.T) {
	s,accounts:=testStore(t)
	ctx:=context.Background()
	testBootstrap(t,s,accounts)
	adminToken,_,err:=s.Login(ctx,"rootadmin",accounts[0].Password)
	if err!=nil { t.Fatal(err) }
	userToken,_,err:=s.Login(ctx,"repair1",accounts[1].Password)
	if err!=nil { t.Fatal(err) }
	h:=NewHandler(s,"setup-secret")
	router:=h.Middleware(h)
	call:=func(token string)*httptest.ResponseRecorder {
		req:=httptest.NewRequest(http.MethodGet,"/api/central/server/summary",nil)
		req.Header.Set("Authorization","Bearer "+token)
		rec:=httptest.NewRecorder()
		router.ServeHTTP(rec,req)
		return rec
	}
	if rec:=call(userToken); rec.Code!=http.StatusForbidden { t.Fatalf("regular user server summary status=%d",rec.Code) }
	if rec:=call(adminToken); rec.Code!=http.StatusOK { t.Fatalf("Super Admin server summary status=%d body=%s",rec.Code,rec.Body.String()) }
}
