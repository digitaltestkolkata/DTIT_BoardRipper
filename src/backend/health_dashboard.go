package main

import (
	"context"
	"encoding/json"
	"net/http"
	"os"
	"runtime"
	"runtime/debug"
	"time"

	"boardripper/centralauth"
	"boardripper/databank"
)

var centralProcessStartedAt = time.Now()

type healthService struct {
	Status string `json:"status"`
	Detail string `json:"detail,omitempty"`
}

func writeHealthJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store, private")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}

// centralNetworkHealthHandler returns a read-only, redacted operational
// snapshot. Authorization is enforced here as well as by Central middleware.
func centralNetworkHealthHandler(auth *centralauth.Handler, scanner *databank.Scanner, pdfIndexEnabled bool) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodGet {
			w.Header().Set("Allow", http.MethodGet)
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		principal, ok := centralauth.FromContext(r.Context())
		if !ok {
			http.Error(w, "unauthorized", http.StatusUnauthorized)
			return
		}
		if principal.Role != centralauth.RoleSuperAdmin {
			http.Error(w, "Super Admin access required", http.StatusForbidden)
			return
		}

		ctx, cancel := context.WithTimeout(r.Context(), 2*time.Second)
		defer cancel()
		clients, err := auth.Store.HealthSummary(ctx, 15*time.Minute)
		if err != nil {
			writeHealthJSON(w, http.StatusServiceUnavailable, map[string]any{
				"generated_at": time.Now().UTC().Format(time.RFC3339Nano),
				"status": "degraded",
				"error": "session metrics temporarily unavailable",
			})
			return
		}

		var mem runtime.MemStats
		runtime.ReadMemStats(&mem)
		var buildInfo *debug.BuildInfo
		buildVersion := "unknown"
		if info, ok := debug.ReadBuildInfo(); ok {
			buildInfo = info
			if info.Main.Version != "" { buildVersion = info.Main.Version }
		}
		_ = buildInfo

		rootState := healthService{Status: "unknown"}
		if scanner != nil {
			if info, statErr := os.Stat(scanner.ScanRoot()); statErr == nil && info.IsDir() {
				rootState = healthService{Status: "healthy"}
			} else {
				rootState = healthService{Status: "inaccessible", Detail: "Configured Library directory is unavailable"}
			}
		}
		pdfState := healthService{Status: "disabled"}
		if pdfIndexEnabled { pdfState = healthService{Status: "healthy"} }
		scanState := "idle"
		if scanner != nil && scanner.ActiveOp() != "" { scanState = "running" }

		services := map[string]healthService{
			"central_api": {Status: "healthy"},
			"license_api": {Status: "unknown", Detail: "License Server protocol and endpoint are not yet verified"},
			"databank": {Status: "healthy", Detail: "Database opened successfully during server startup"},
			"pdf_index": pdfState,
			"library": rootState,
			"mdns": {Status: "unknown", Detail: "Advertiser lifecycle telemetry is not yet exposed"},
		}
		overall := "healthy"
		if rootState.Status != "healthy" { overall = "degraded" }

		payload := map[string]any{
			"generated_at": time.Now().UTC().Format(time.RFC3339Nano),
			"overall_status": overall,
			"uptime_seconds": int64(time.Since(centralProcessStartedAt).Seconds()),
			"build_version": buildVersion,
			"runtime": map[string]any{
				"go_version": runtime.Version(),
				"goroutines": runtime.NumGoroutine(),
				"heap_alloc_bytes": mem.HeapAlloc,
				"heap_sys_bytes": mem.HeapSys,
				"gc_count": mem.NumGC,
				"last_gc_unix_nano": mem.LastGC,
			},
			"services": services,
			"scanner": map[string]any{
				"state": scanState,
				"last_scan": scannerStatus(scanner),
			},
			"clients": clients,
		}
		writeHealthJSON(w, http.StatusOK, payload)
	}
}

func scannerStatus(scanner *databank.Scanner) any {
	if scanner == nil { return map[string]any{"status": "unknown"} }
	status := scanner.Status()
	return map[string]any{
		"running": status.Running,
		"total": status.Total,
		"scanned": status.Scanned,
		"errors": status.Errors,
		"completed_at": status.CompletedAt,
	}
}
