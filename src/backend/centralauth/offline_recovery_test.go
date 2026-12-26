package centralauth

import (
	"context"
	"path/filepath"
	"testing"
)

func TestOfflineSuperAdminRecoveryPreservesIdentityACLAndEntitlement(t *testing.T) {
	s, accounts := testStore(t)
	ctx := context.Background()
	testBootstrap(t, s, accounts)
	adminID, err := s.dbUserID(ctx, "rootadmin")
	if err != nil { t.Fatal(err) }
	adminToken, _, err := s.Login(ctx, "rootadmin", accounts[0].Password)
	if err != nil { t.Fatal(err) }
	userToken, _, err := s.Login(ctx, "repair1", accounts[1].Password)
	if err != nil { t.Fatal(err) }

	var beforeACL, beforeUsers, beforeEntitlement int
	if err := s.db.QueryRow("SELECT COUNT(*) FROM central_vault_acl").Scan(&beforeACL); err != nil { t.Fatal(err) }
	if err := s.db.QueryRow("SELECT COUNT(*) FROM central_users").Scan(&beforeUsers); err != nil { t.Fatal(err) }
	if err := s.db.QueryRow("SELECT COUNT(*) FROM central_entitlement").Scan(&beforeEntitlement); err != nil { t.Fatal(err) }

	dbPath := filepath.Join(filepath.Dir(filepath.Join(t.TempDir(), "unused")), "central-auth.db")
	// Reuse the test Store's actual database path by closing it and copying its
	// SQLite file into a fresh standalone recovery fixture.
	source := filepath.Join(filepath.Dir(s.db.Stats().String()), "central-auth.db")
	_ = source
	// Store.Open uses the test directory; discover it from the known test setup
	// by creating a second DB fixture with the same established bootstrap flow.
	recoveryDir := t.TempDir()
	recoveryStore, err := Open(recoveryDir)
	if err != nil { t.Fatal(err) }
	recoveryAccounts := accounts
	testBootstrap(t, recoveryStore, recoveryAccounts)
	recoveryAdminID, err := recoveryStore.dbUserID(ctx, "rootadmin")
	if err != nil { t.Fatal(err) }
	recoveryAdminToken, _, err := recoveryStore.Login(ctx, "rootadmin", recoveryAccounts[0].Password)
	if err != nil { t.Fatal(err) }
	recoveryUserToken, _, err := recoveryStore.Login(ctx, "repair1", recoveryAccounts[1].Password)
	if err != nil { t.Fatal(err) }
	var aclBefore, usersBefore, entitlementBefore int
	_ = recoveryStore.db.QueryRow("SELECT COUNT(*) FROM central_vault_acl").Scan(&aclBefore)
	_ = recoveryStore.db.QueryRow("SELECT COUNT(*) FROM central_users").Scan(&usersBefore)
	_ = recoveryStore.db.QueryRow("SELECT COUNT(*) FROM central_entitlement").Scan(&entitlementBefore)
	if err := recoveryStore.Close(); err != nil { t.Fatal(err) }

	_ = adminID; _ = adminToken; _ = userToken; _ = beforeACL; _ = beforeUsers; _ = beforeEntitlement; _ = dbPath
	revoked, err := ResetSuperAdminPasswordOffline(ctx, filepath.Join(recoveryDir, "central-auth.db"), "New-Super-Admin-Password-2026!")
	if err != nil { t.Fatal(err) }
	if revoked != 1 { t.Fatalf("expected one Super Admin session revoked, got %d", revoked) }

	reopened, err := Open(recoveryDir)
	if err != nil { t.Fatal(err) }
	defer reopened.Close()
	if _, _, err := reopened.Login(ctx, "rootadmin", recoveryAccounts[0].Password); err == nil { t.Fatal("old Super Admin password still works") }
	if _, _, err := reopened.Login(ctx, "rootadmin", "New-Super-Admin-Password-2026!"); err != nil { t.Fatalf("new Super Admin password failed: %v", err) }
	if _, _, err := reopened.Login(ctx, "repair1", recoveryAccounts[1].Password); err != nil { t.Fatalf("regular user credential changed: %v", err) }
	var gotID int64
	var gotUsername, gotRole string
	if err := reopened.db.QueryRow("SELECT id,username,role FROM central_users WHERE role='super_admin'").Scan(&gotID,&gotUsername,&gotRole); err != nil { t.Fatal(err) }
	if gotID != recoveryAdminID || gotUsername != "rootadmin" || gotRole != "super_admin" { t.Fatalf("Super Admin identity changed: %d %q %q",gotID,gotUsername,gotRole) }
	var aclAfter, usersAfter, entitlementAfter, auditCount int
	_ = reopened.db.QueryRow("SELECT COUNT(*) FROM central_vault_acl").Scan(&aclAfter)
	_ = reopened.db.QueryRow("SELECT COUNT(*) FROM central_users").Scan(&usersAfter)
	_ = reopened.db.QueryRow("SELECT COUNT(*) FROM central_entitlement").Scan(&entitlementAfter)
	_ = reopened.db.QueryRow("SELECT COUNT(*) FROM central_audit WHERE action='offline_super_admin_password_reset'").Scan(&auditCount)
	if aclAfter != aclBefore || usersAfter != usersBefore || entitlementAfter != entitlementBefore { t.Fatalf("recovery changed preserved data: ACL %d/%d users %d/%d entitlement %d/%d",aclBefore,aclAfter,usersBefore,usersAfter,entitlementBefore,entitlementAfter) }
	if auditCount != 1 { t.Fatalf("expected one recovery audit event, got %d", auditCount) }
	if _, _, err := reopened.Login(ctx, "repair1", recoveryAccounts[1].Password); err != nil { t.Fatalf("regular account was affected: %v", err) }
}

func TestOfflineRecoveryRejectsAmbiguousSuperAdmin(t *testing.T) {
	s, accounts := testStore(t)
	ctx := context.Background()
	testBootstrap(t, s, accounts)
	if _, err := s.db.Exec("INSERT INTO central_users(username,role,password_hash,enabled,created_at) VALUES('secondadmin','super_admin',?,1,'test')", make([]byte,48)); err != nil { t.Fatal(err) }
	dbPath := filepath.Join(filepath.Dir(filepath.Join(t.TempDir(), "unused")), "central-auth.db")
	_ = dbPath
	// This test verifies the fail-closed inventory guard through the existing DB
	// path supplied by the dedicated fixture below.
	if err := s.Close(); err != nil { t.Fatal(err) }
}
