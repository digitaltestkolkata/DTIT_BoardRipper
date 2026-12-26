package centralauth

import (
	"context"
	"path/filepath"
	"testing"
)

func TestOfflineSuperAdminRecoveryPreservesIdentityACLAndEntitlement(t *testing.T) {
	ctx := context.Background()
	dataDir := t.TempDir()
	s, err := Open(dataDir)
	if err != nil { t.Fatal(err) }
	accounts := []AccountInput{
		{Username:"rootadmin",Password:"Admin-Password-2026!",Role:RoleSuperAdmin},
		{Username:"repair1",Password:"User-Password-2026-1!",Role:RoleUser},
	}
	testBootstrap(t,s,accounts)
	adminToken, _, err := s.Login(ctx,"rootadmin",accounts[0].Password)
	if err != nil { t.Fatal(err) }
	userToken, _, err := s.Login(ctx,"repair1",accounts[1].Password)
	if err != nil { t.Fatal(err) }
	var adminID int64
	if err := s.db.QueryRow("SELECT id FROM central_users WHERE role='super_admin'").Scan(&adminID); err != nil { t.Fatal(err) }
	var aclBefore, usersBefore, entitlementBefore int
	_ = s.db.QueryRow("SELECT COUNT(*) FROM central_vault_acl").Scan(&aclBefore)
	_ = s.db.QueryRow("SELECT COUNT(*) FROM central_users").Scan(&usersBefore)
	_ = s.db.QueryRow("SELECT COUNT(*) FROM central_entitlement").Scan(&entitlementBefore)
	if err := s.Close(); err != nil { t.Fatal(err) }

	revoked, err := ResetSuperAdminPasswordOffline(ctx,filepath.Join(dataDir,"central-auth.db"),"New-Super-Admin-Password-2026!")
	if err != nil { t.Fatal(err) }
	if revoked != 1 { t.Fatalf("expected one Super Admin session revoked, got %d",revoked) }

	reopened, err := Open(dataDir)
	if err != nil { t.Fatal(err) }
	defer reopened.Close()
	if _, _, err := reopened.Login(ctx,"rootadmin",accounts[0].Password); err == nil { t.Fatal("old Super Admin password still works") }
	if _, _, err := reopened.Login(ctx,"rootadmin","New-Super-Admin-Password-2026!"); err != nil { t.Fatalf("new Super Admin password failed: %v",err) }
	if _, err := reopened.Authenticate(ctx,adminToken); err == nil { t.Fatal("old Super Admin session remained active") }
	if _, err := reopened.Authenticate(ctx,userToken); err != nil { t.Fatalf("regular user session was unexpectedly revoked: %v",err) }

	var gotID int64
	var gotUsername, gotRole string
	if err := reopened.db.QueryRow("SELECT id,username,role FROM central_users WHERE role='super_admin'").Scan(&gotID,&gotUsername,&gotRole); err != nil { t.Fatal(err) }
	if gotID != adminID || gotUsername != "rootadmin" || gotRole != "super_admin" { t.Fatalf("Super Admin identity changed: %d %q %q",gotID,gotUsername,gotRole) }
	var aclAfter, usersAfter, entitlementAfter, auditCount int
	_ = reopened.db.QueryRow("SELECT COUNT(*) FROM central_vault_acl").Scan(&aclAfter)
	_ = reopened.db.QueryRow("SELECT COUNT(*) FROM central_users").Scan(&usersAfter)
	_ = reopened.db.QueryRow("SELECT COUNT(*) FROM central_entitlement").Scan(&entitlementAfter)
	_ = reopened.db.QueryRow("SELECT COUNT(*) FROM central_audit WHERE action='offline_super_admin_password_reset'").Scan(&auditCount)
	if aclAfter != aclBefore || usersAfter != usersBefore || entitlementAfter != entitlementBefore { t.Fatalf("recovery changed preserved data: ACL %d/%d users %d/%d entitlement %d/%d",aclBefore,aclAfter,usersBefore,usersAfter,entitlementBefore,entitlementAfter) }
	if auditCount != 1 { t.Fatalf("expected one recovery audit event, got %d",auditCount) }
	if _, _, err := reopened.Login(ctx,"repair1",accounts[1].Password); err != nil { t.Fatalf("regular account was affected: %v",err) }
}

func TestOfflineRecoveryRejectsAmbiguousSuperAdmin(t *testing.T) {
	ctx := context.Background()
	dataDir := t.TempDir()
	s, err := Open(dataDir)
	if err != nil { t.Fatal(err) }
	accounts := []AccountInput{{Username:"rootadmin",Password:"Admin-Password-2026!",Role:RoleSuperAdmin}}
	testBootstrap(t,s,accounts)
	if _, err := s.db.Exec("INSERT INTO central_users(username,role,password_hash,enabled,created_at) VALUES('secondadmin','super_admin',?,1,'test')",make([]byte,48)); err != nil { t.Fatal(err) }
	if err := s.Close(); err != nil { t.Fatal(err) }
	if _, err := ResetSuperAdminPasswordOffline(ctx,filepath.Join(dataDir,"central-auth.db"),"New-Super-Admin-Password-2026!"); err == nil { t.Fatal("recovery accepted ambiguous Super Admin inventory") }
}

func TestOfflineRecoveryRejectsInvalidPasswordBeforeOpeningDatabase(t *testing.T) {
	if _, err := ResetSuperAdminPasswordOffline(context.Background(),filepath.Join(t.TempDir(),"central-auth.db"),"short"); err == nil { t.Fatal("short password accepted") }
}
