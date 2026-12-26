package centralauth

import (
	"context"
	"testing"
	"time"
)

func TestHealthSummaryIsRedactedAndAggregated(t *testing.T) {
	store, err := Open(t.TempDir())
	if err != nil { t.Fatal(err) }
	defer store.Close()

	if _, err := store.CreateUser(context.Background(), "health-user", "correct horse battery staple"); err != nil {
		t.Fatal(err)
	}
	token, principal, err := store.Login(context.Background(), "health-user", "correct horse battery staple")
	if err != nil { t.Fatal(err) }
	if token == "" { t.Fatal("expected session token") }
	store.Audit(context.Background(), principal, "192.0.2.10:1234", "login_success", "/api/central/login", 200)
	store.AuditSystem(context.Background(), "health-user", "192.0.2.10", "login_failed", "/api/central/login", 401)

	summary, err := store.HealthSummary(context.Background(), 15*time.Minute)
	if err != nil { t.Fatal(err) }
	if got := summary["active_sessions"]; got != int64(1) { t.Fatalf("active_sessions = %#v, want 1", got) }
	if got := summary["recent_authenticated_activity"]; got != int64(1) { t.Fatalf("recent_authenticated_activity = %#v, want 1", got) }
	if got := summary["recent_auth_failures"]; got != int64(1) { t.Fatalf("recent_auth_failures = %#v, want 1", got) }
	for _, forbidden := range []string{"token", "token_hash", "source_ip", "session_id", "password"} {
		if _, exists := summary[forbidden]; exists { t.Fatalf("health summary leaked forbidden field %q", forbidden) }
	}
	events, ok := summary["recent_events"].([]map[string]any)
	if !ok || len(events) != 2 { t.Fatalf("recent_events = %#v, want two redacted events", summary["recent_events"]) }
	for _, event := range events {
		for _, forbidden := range []string{"token", "token_hash", "source_ip", "session_id", "username", "resource"} {
			if _, exists := event[forbidden]; exists { t.Fatalf("health event leaked forbidden field %q", forbidden) }
		}
	}
}
