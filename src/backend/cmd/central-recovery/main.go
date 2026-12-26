package main

import (
	"bufio"
	"context"
	"fmt"
	"os"
	"path/filepath"
	"time"

	"boardripper/centralauth"
)

func main() {
	programData := os.Getenv("ProgramData")
	if programData == "" {
		fmt.Fprintln(os.Stderr, "Recovery is supported only on Windows Central Server installations.")
		os.Exit(2)
	}
	databasePath := filepath.Join(programData, "DTIT", "Central", "central-auth.db")
	fmt.Fprintln(os.Stderr, "Enter the new Super Admin password (12-256 characters):")
	scanner := bufio.NewScanner(os.Stdin)
	scanner.Buffer(make([]byte, 256), 258)
	if !scanner.Scan() {
		fmt.Fprintln(os.Stderr, "Could not read password input.")
		os.Exit(2)
	}
	first := scanner.Text()
	fmt.Fprintln(os.Stderr, "Confirm the new Super Admin password:")
	if !scanner.Scan() {
		first = ""
		fmt.Fprintln(os.Stderr, "Could not read password confirmation.")
		os.Exit(2)
	}
	second := scanner.Text()
	if first != second {
		first, second = "", ""
		fmt.Fprintln(os.Stderr, "Password confirmation did not match.")
		os.Exit(2)
	}
	if len(first) < 12 || len(first) > 256 {
		first, second = "", ""
		fmt.Fprintln(os.Stderr, "Password must contain 12 to 256 characters.")
		os.Exit(2)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	revoked, err := centralauth.ResetSuperAdminPasswordOffline(ctx, databasePath, first)
	first, second = "", ""
	if err != nil {
		fmt.Fprintln(os.Stderr, "Offline recovery failed:", err)
		os.Exit(1)
	}
	fmt.Printf("Recovery completed. Existing Super Admin account retained; %d active session(s) revoked.\n", revoked)
}
