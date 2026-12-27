package centraldiscovery

import (
	"reflect"
	"testing"
)

func TestParseIPNeighbor(t *testing.T) {
	raw := []byte("192.168.1.20 dev Ethernet lladdr aa:bb:cc:dd:ee:ff REACHABLE\n192.168.1.21 dev Wi-Fi FAILED\n")
	got := parseIPNeighbor(raw)
	if len(got) != 2 { t.Fatalf("got %d neighbors, want 2", len(got)) }
	want := Neighbor{IP: "192.168.1.20", MAC: "aa:bb:cc:dd:ee:ff", Interface: "Ethernet", State: "REACHABLE", Source: "os-neighbor-cache"}
	if !reflect.DeepEqual(got[0], want) { t.Fatalf("first neighbor = %#v, want %#v", got[0], want) }
	if got[1].MAC != "" || got[1].State != "FAILED" { t.Fatalf("failed neighbor should not invent MAC: %#v", got[1]) }
}

func TestParseARPTable(t *testing.T) {
	raw := []byte("Interface: 192.168.1.10 --- 0x8\n  Internet Address      Physical Address      Type\n  192.168.1.1           aa-bb-cc-dd-ee-ff     dynamic\n  192.168.1.30          11:22:33:44:55:66     dynamic\n")
	got := parseARPTable(raw)
	if len(got) != 2 { t.Fatalf("got %d neighbors, want 2", len(got)) }
	if got[0].IP != "192.168.1.1" || got[0].MAC != "aa:bb:cc:dd:ee:ff" { t.Fatalf("unexpected Windows ARP row: %#v", got[0]) }
	if got[1].IP != "192.168.1.30" || got[1].MAC != "11:22:33:44:55:66" { t.Fatalf("unexpected Unix ARP row: %#v", got[1]) }
}

func TestSnapshotHasExplicitLimitations(t *testing.T) {
	got := Snapshot()
	if got.Hostname == "" { t.Fatal("hostname should be available") }
	if len(got.Limitations) < 3 { t.Fatal("expected explicit discovery limitations") }
}
