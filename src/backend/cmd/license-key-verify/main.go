package main

import (
	"crypto/ed25519"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/hex"
	"flag"
	"fmt"
	"os"
	"strings"
)

func main() {
	privatePath := flag.String("private", "", "server-only base64 Ed25519 private key file")
	publicPath := flag.String("public", "", "public DER/SPKI base64 key file to compare")
	flag.Parse()
	if *privatePath == "" || *publicPath == "" {
		fail("usage: license-key-verify -private <server-private.key> -public <client-public.der.b64>")
	}
	privateRaw, err := os.ReadFile(*privatePath)
	if err != nil { fail("cannot read server private key: " + err.Error()) }
	publicRaw, err := os.ReadFile(*publicPath)
	if err != nil { fail("cannot read candidate public key: " + err.Error()) }

	privateBytes, err := base64.StdEncoding.DecodeString(strings.TrimSpace(string(privateRaw)))
	if err != nil || len(privateBytes) != ed25519.PrivateKeySize { fail("server private key is not valid base64 Ed25519 private key material") }
	privateKey := ed25519.PrivateKey(privateBytes)
	derived := privateKey.Public().(ed25519.PublicKey)
	derivedDER, err := x509.MarshalPKIXPublicKey(derived)
	if err != nil { fail("cannot derive public key: " + err.Error()) }

	candidateDER, err := base64.StdEncoding.DecodeString(strings.TrimSpace(string(publicRaw)))
	if err != nil { fail("candidate public key is not valid base64 DER/SPKI") }
	parsed, err := x509.ParsePKIXPublicKey(candidateDER)
	if err != nil { fail("candidate public key is not valid DER/SPKI: " + err.Error()) }
	candidate, ok := parsed.(ed25519.PublicKey)
	if !ok || len(candidate) != ed25519.PublicKeySize { fail("candidate key is not Ed25519") }

	derivedHash := sha256.Sum256(derivedDER)
	candidateHash := sha256.Sum256(candidateDER)
	fmt.Printf("Server-derived public SHA-256: %s\n", hex.EncodeToString(derivedHash[:]))
	fmt.Printf("Candidate public SHA-256:      %s\n", hex.EncodeToString(candidateHash[:]))
	if !ed25519.PublicKey(candidate).Equal(derived) {
		fmt.Println("RESULT: MISMATCH — activation issuance MUST remain disabled.")
		os.Exit(3)
	}
	fmt.Println("RESULT: MATCHED — key pair cryptographically verified.")
}

func fail(message string) { fmt.Fprintln(os.Stderr, "license-key-verify:", message); os.Exit(2) }
