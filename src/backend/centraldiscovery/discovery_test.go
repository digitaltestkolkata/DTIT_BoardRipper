package centraldiscovery

import (
	"bytes"
	"encoding/binary"
	"testing"
	"strings"
)

func TestMakeResponseAdvertisesOnlyServiceAndHostMetadata(t *testing.T) {
	response := makeResponse(0x1234, "DTIT-SERVER", 8787)
	if len(response) < 12 { t.Fatal("response is shorter than DNS header") }
	if got := binary.BigEndian.Uint16(response[:2]); got != 0x1234 { t.Fatalf("transaction ID = %#x", got) }
	if got := binary.BigEndian.Uint16(response[2:4]); got&0x8400 != 0x8400 { t.Fatalf("flags = %#x, want authoritative response", got) }
	if got := binary.BigEndian.Uint16(response[6:8]); got != 3 { t.Fatalf("answer count = %d, want 3", got) }
	if !bytes.Contains(response, []byte("host=DTIT-SERVER")) { t.Fatal("TXT record does not include canonical hostname") }
	if !bytes.Contains(response, []byte("port=8787")) { t.Fatal("TXT record does not include HTTPS port") }
	if !bytes.Contains(response, []byte("proto=https")) { t.Fatal("TXT record does not identify HTTPS") }
	if bytes.Contains(response, []byte("bootstrap")) || bytes.Contains(response, []byte("token")) { t.Fatal("response must not disclose credentials") }
}

func TestEncodeNameRejectsInvalidLabel(t *testing.T) {
	if got := encodeName(strings.Repeat("x", 64) + ".local"); got != nil {
		t.Fatal("expected invalid DNS label to be rejected")
	}
}
