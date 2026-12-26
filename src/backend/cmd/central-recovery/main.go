package main

import (
	"bufio"
	"context"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"boardripper/centralauth"
)

func readSecret(reader *bufio.Reader) (string, error) {
	value, err := reader.ReadString('\n')
	if err != nil && len(value) == 0 { return "", err }
	value = strings.TrimSuffix(value, "\n")
	value = strings.TrimSuffix(value, "\r")
	return value, nil
}

func main() {
	programData := os.Getenv("ProgramData")
	if programData == "" {
		fmt.Fprintln(os.Stderr, "Recovery is supported only on Windows Central Server installations.")
		os.Exit(2)
	}
	databasePath := filepath.Join(programData, "DTIT", "Central", "central-auth.db")
	fmt.Fprintln(os.Stderr, "Enter the new Super Admin password (12-256 characters):")
	reader := bufio.NewReader(os.Stdin)
	first, err := readSecret(reader)
	if err != nil { fmt.Fprintln(os.Stderr, "Could not read password input."); os.Exit(2) }
	fmt.Fprintln(os.Stderr, "Confirm the new Super Admin password:")
	second, err := readSecret(reader)
	if err != nil || first != second {
		first = ""; second = ""
		fmt.Fprintln(os.Stderr, "Password confirmation did not match.")
		os.Exit(2)
	}
	if len(first) < 12 || len(first) > 256 {
		first = ""; second = ""
		fmt.Fprintln(os.Stderr, "Password must contain 12 to 256 characters.")
		os.Exit(2)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	revoked, err := centralauth.ResetSuperAdminPasswordOffline(ctx, databasePath, first)
	first = ""; second = ""
	if err != nil {
		fmt.Fprintln(os.Stderr, "Offline recovery failed:", err)
		os.Exit(1)
	}
	fmt.Printf("Recovery completed. Existing Super Admin account retained; %d active session(s) revoked.\n", revoked)
}
