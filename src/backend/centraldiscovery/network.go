// Package centraldiscovery provides read-only LAN inventory for DTIT Central.
// It reports local adapter identities and the operating system's existing
// neighbor cache. It does not probe arbitrary addresses or cross subnet bounds.
package centraldiscovery

import (
	"bufio"
	"bytes"
	"net"
	"os/exec"
	"runtime"
	"strings"
	"time"
)

type Adapter struct {
	Name       string   `json:"name"`
	MAC        string   `json:"mac,omitempty"`
	Up         bool     `json:"up"`
	IPv4       []string `json:"ipv4"`
}

type Neighbor struct {
	IP        string `json:"ip"`
	MAC       string `json:"mac,omitempty"`
	Interface string `json:"interface,omitempty"`
	State     string `json:"state,omitempty"`
	Source    string `json:"source"`
}

type NetworkSnapshot struct {
	CollectedAt time.Time  `json:"collectedAt"`
	Hostname    string     `json:"hostname"`
	Adapters    []Adapter  `json:"adapters"`
	Neighbors   []Neighbor `json:"neighbors"`
	Limitations []string   `json:"limitations"`
}

func Snapshot() NetworkSnapshot {
	result := NetworkSnapshot{
		CollectedAt: time.Now().UTC(),
		Hostname: Hostname(),
		Adapters: []Adapter{},
		Neighbors: []Neighbor{},
		Limitations: []string{
			"Neighbor entries come from the operating-system cache; devices that have not communicated with this PC may not appear.",
			"MAC addresses are only visible on the local Layer-2 network; routers do not forward MAC addresses across subnets.",
			"No subnet sweep, port scan, login attempt, or remote file access is performed.",
		},
	}
	ifaces, err := net.Interfaces()
	if err == nil {
		for _, iface := range ifaces {
			entry := Adapter{Name: iface.Name, MAC: iface.HardwareAddr.String(), Up: iface.Flags&net.FlagUp != 0, IPv4: []string{}}
			addrs, _ := iface.Addrs()
			for _, addr := range addrs {
				ip, _, parseErr := net.ParseCIDR(addr.String())
				if parseErr == nil && ip.To4() != nil && !ip.IsLoopback() {
					entry.IPv4 = append(entry.IPv4, addr.String())
				}
			}
			if len(entry.IPv4) > 0 || entry.MAC != "" {
				result.Adapters = append(result.Adapters, entry)
			}
		}
	}
	result.Neighbors = readNeighborCache()
	return result
}

func readNeighborCache() []Neighbor {
	var cmd *exec.Cmd
	switch runtime.GOOS {
	case "windows":
		cmd = exec.Command("arp", "-a")
	case "linux":
		cmd = exec.Command("ip", "neigh", "show")
	case "darwin":
		cmd = exec.Command("arp", "-an")
	default:
		return []Neighbor{}
	}
	out, err := cmd.Output()
	if err != nil {
		return []Neighbor{}
	}
	if runtime.GOOS == "linux" {
		return parseIPNeighbor(out)
	}
	return parseARPTable(out)
}

func parseIPNeighbor(raw []byte) []Neighbor {
	var items []Neighbor
	scanner := bufio.NewScanner(bytes.NewReader(raw))
	for scanner.Scan() {
		fields := strings.Fields(scanner.Text())
		if len(fields) < 4 { continue }
		ip := net.ParseIP(fields[0])
		if ip == nil { continue }
		item := Neighbor{IP: ip.String(), Source: "os-neighbor-cache"}
		for i := 1; i+1 < len(fields); i++ {
			switch fields[i] {
			case "lladdr":
				item.MAC = strings.ToLower(fields[i+1])
			case "dev":
				item.Interface = fields[i+1]
			}
		}
		item.State = fields[len(fields)-1]
		items = append(items, item)
	}
	return items
}

func parseARPTable(raw []byte) []Neighbor {
	var items []Neighbor
	scanner := bufio.NewScanner(bytes.NewReader(raw))
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		fields := strings.Fields(line)
		for i, field := range fields {
			ip := net.ParseIP(strings.Trim(field, "()"))
			if ip == nil || ip.To4() == nil { continue }
			mac := ""
			for _, candidate := range fields[i+1:] {
				candidate = strings.Trim(candidate, "()")
				if strings.Count(candidate, ":") == 5 || strings.Count(candidate, "-") == 5 {
					mac = strings.ToLower(strings.ReplaceAll(candidate, "-", ":"))
					break
				}
			}
			if mac != "" {
				items = append(items, Neighbor{IP: ip.String(), MAC: mac, Source: "os-arp-cache"})
			}
			break
		}
	}
	return items
}
