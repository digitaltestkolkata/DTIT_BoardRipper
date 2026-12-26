# DTIT License Studio and Offline Activation Fix

## Changes
- Manager launches each dialog in an independent visible PowerShell process and logs the child PID; the Manager window remains alive.
- License Studio launcher validates its UI, engine and PowerShell paths and reports launch failures in a visible dialog.
- Production signing-key selector is locked to ProgramData\DTIT\License\signing-private.key. The UI no longer permits selecting an unrelated legacy private key for production issuance.
- Offline .dtitlic issuance now validates the existing production Ed25519 private key against the public key embedded in the installed Client package using license-key-verify.exe before signing.
- Offline issuance refuses to continue if the verifier, public-key configuration, production private key, fingerprint, or .dtitlic output path is invalid.
- Existing signing key, TLS key, license database and active license records are not regenerated, replaced, or migrated by these changes.
- Windows workflow branch trigger includes this fix branch and already validates PowerShell syntax, Go licensing tests, desktop licensing tests, frontend build and both LAN installers.

## Online activation
Online issuance continues to use the fixed production database:
C:\ProgramData\DTIT\License\dtit-licenses.db

The existing License Server endpoint remains HTTPS TCP 8788. Online issuance is fail-closed when the server signing identity does not match the Client public key.

## Offline activation
Offline .dtitlic files are generated locally and signed with the same existing production Ed25519 key trusted by the Client. Client import remains local and does not require a network connection. The file is bound to the exact 64-character installation fingerprint.

## Verification required before deployment
- Windows PowerShell parser validation for Manager, Studio launcher and Owner UI scripts.
- Go tests for offline license generation and signature validation.
- Desktop unit tests for signed token verification and offline import.
- Windows Server installer build and Client installer build from the same successful workflow run.
- On the Server PC, verify Studio opens while Manager remains open.
- Issue one test offline license for a test installation fingerprint, import it on the matching Client, and confirm status is Offline signed license.
- Test online activation against the production License Server on port 8788 and confirm the active DB path.
- Verify the existing production key file and license database hashes/backup before and after deployment; do not replace either file.
