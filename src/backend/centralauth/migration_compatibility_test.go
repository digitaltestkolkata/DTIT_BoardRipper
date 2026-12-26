package centralauth

import (
	"context"
	"path/filepath"
	"testing"
)

func TestOpenPreservesPopulatedIdentitySessionsEntitlementAndACL(t *testing.T) {
	ctx:=context.Background()
	dataDir:=filepath.Join(t.TempDir(),"central-data")
	s,err:=Open(dataDir)
	if err!=nil { t.Fatal(err) }
	accounts:=[]AccountInput{
		{Username:"rootadmin",Password:"Admin-Password-2026!",Role:RoleSuperAdmin},
		{Username:"repair1",Password:"User-Password-2026-1!",Role:RoleUser},
		{Username:"repair2",Password:"User-Password-2026-2!",Role:RoleUser},
		{Username:"repair3",Password:"User-Password-2026-3!",Role:RoleUser},
		{Username:"repair4",Password:"User-Password-2026-4!",Role:RoleUser},
	}
	testBootstrap(t,s,accounts)
	token,principal,err:=s.Login(ctx,"repair1",accounts[1].Password)
	if err!=nil { t.Fatal(err) }
	ruleID,err:=s.SetACLRule(ctx,ACLRule{
		SubjectType:"role",SubjectID:"user",ResourcePath:"Dell/Latitude/board.brd",
		Permission:"read",Effect:"allow",Inherit:true,
	})
	if err!=nil { t.Fatal(err) }
	if err:=s.Close(); err!=nil { t.Fatal(err) }

	reopened,err:=Open(dataDir)
	if err!=nil { t.Fatal(err) }
	defer reopened.Close()
	got,err:=reopened.Authenticate(ctx,token)
	if err!=nil { t.Fatalf("existing session was not preserved: %v",err) }
	if got.ID!=principal.ID || got.Username!="repair1" { t.Fatalf("user identity changed after reopen: %#v",got) }
	rules,err:=reopened.ListACLRules(ctx)
	if err!=nil { t.Fatal(err) }
	foundExplicitRule:=false
	for _,rule:=range rules { if rule.ID==ruleID && rule.ResourcePath=="Dell/Latitude/board.brd" && rule.SubjectID=="user" { foundExplicitRule=true } }
	if !foundExplicitRule { t.Fatalf("existing explicit ACL row was not preserved: %#v",rules) }
	decision,err:=reopened.EvaluateVaultAccess(ctx,principal.ID,"Dell/Latitude/board.brd","read")
	if err!=nil { t.Fatal(err) }
	if !decision.Allowed { t.Fatalf("explicit existing ACL decision changed after reopen: %#v",decision) }
	features,expires,plan,err:=reopened.EntitlementInfo(ctx)
	if err!=nil { t.Fatal(err) }
	if plan!="professional" || expires<=0 || len(features)==0 { t.Fatalf("existing entitlement was not preserved: plan=%q expires=%d features=%v",plan,expires,features) }
}
