package main

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/base32"
	"encoding/hex"
	"flag"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/google/uuid"
	"boardripper/licensing"
)

func main() {
	programData := os.Getenv("ProgramData")
	if programData == "" { programData = filepath.Join(os.Getenv("SystemDrive"), "ProgramData") }
	defaultDB := filepath.Join(programData, "DTIT", "License", "dtit-licenses.db")
	dbPath := flag.String("db", defaultDB, "license database path (server-local)")
	plan := flag.String("plan", "", "license plan: standard, professional, enterprise")
	days := flag.Int("days", 365, "validity in days; 0 means perpetual")
	devices := flag.Int("devices", 1, "maximum device activations")
	bind := flag.String("bind-fingerprint", "", "optional installation fingerprint to bind this key to")
	flag.Parse()

	normalizedPlan := strings.ToLower(strings.TrimSpace(*plan))
	features := licensing.FeaturesForPlan(normalizedPlan)
	if len(features) == 0 || normalizedPlan == "trial" {
		fail("plan must be standard, professional, or enterprise")
	}
	if *days < 0 || *days > 3650 { fail("days must be between 0 and 3650") }
	if *devices < 1 || *devices > 100 { fail("devices must be between 1 and 100") }
	fingerprint := strings.ToLower(strings.TrimSpace(*bind))
	if fingerprint != "" && (len(fingerprint) != 64 || !isHex(fingerprint)) {
		fail("bind-fingerprint must be a 64-character SHA-256 hex fingerprint")
	}

	key, err := newActivationKey()
	if err != nil { fail("could not generate activation key: " + err.Error()) }
	sum := sha256.Sum256([]byte(key))
	var expiry *time.Time
	if *days > 0 { value := time.Now().UTC().Add(time.Duration(*days) * 24 * time.Hour); expiry = &value }

	if err := os.MkdirAll(filepath.Dir(*dbPath), 0700); err != nil { fail("cannot create license data directory: " + err.Error()) }
	store, err := licensing.OpenStore(*dbPath)
	if err != nil { fail("cannot open license database: " + err.Error()) }
	defer store.Close()
	record := licensing.LicenseRecord{
		LicenseID: uuid.NewString(),
		KeyHash: hex.EncodeToString(sum[:]),
		Plan: normalizedPlan,
		Features: features,
		ExpiresAt: expiry,
		MaxDevices: *devices,
		Status: "active",
		BoundFingerprint: fingerprint,
	}
	if err := store.CreateLicense(record, time.Now().UTC()); err != nil { fail("license was not issued: " + err.Error()) }

	fmt.Println("DTIT activation license issued.")
	fmt.Printf("License ID: %s\n", record.LicenseID)
	fmt.Printf("Plan: %s\n", record.Plan)
	fmt.Printf("Maximum devices: %d\n", record.MaxDevices)
	if expiry == nil { fmt.Println("Expires: never") } else { fmt.Printf("Expires (UTC): %s\n", expiry.Format(time.RFC3339)) }
	if fingerprint != "" { fmt.Printf("Bound installation fingerprint: %s\n", fingerprint) } else { fmt.Println("Device binding: first successful activation") }
	fmt.Println("Activation key (shown once; store securely):")
	fmt.Println(key)
}

func newActivationKey() (string, error) {
	raw := make([]byte, 20)
	if _, err := rand.Read(raw); err != nil { return "", err }
	encoded := base32.StdEncoding.WithPadding(base32.NoPadding).EncodeToString(raw)
	parts := make([]string, 0, 5)
	for len(encoded) > 0 {
		n := 5; if len(encoded) < n { n = len(encoded) }
		parts = append(parts, encoded[:n]); encoded = encoded[n:]
	}
	return "DTIT-" + strings.Join(parts, "-"), nil
}
func isHex(value string) bool { _, err := hex.DecodeString(value); return err == nil }
func fail(message string) { fmt.Fprintln(os.Stderr, "license-issue:", message); os.Exit(1) }
