// Package centraldiscovery implements the minimal DNS-SD responder used by
// DTIT Central Server. It advertises only a non-secret hostname and HTTPS port.
package centraldiscovery

import (
	"context"
	"bytes"
	"encoding/binary"
	"log"
	"net"
	"os"
	"strings"
	"time"
)

const (
	serviceName = "_dtit-central._tcp.local"
	mdnsGroup   = "224.0.0.251:5353"
)

func encodeName(name string) []byte {
	var out []byte
	for _, label := range strings.Split(strings.TrimSuffix(name, "."), ".") {
		if len(label) == 0 || len(label) > 63 { return nil }
		out = append(out, byte(len(label)))
		out = append(out, label...)
	}
	return append(out, 0)
}

func rr(name string, typ uint16, ttl uint32, data []byte) []byte {
	n := encodeName(name)
	if n == nil { return nil }
	out := append([]byte{}, n...)
	out = binary.BigEndian.AppendUint16(out, typ)
	out = binary.BigEndian.AppendUint16(out, 1) // IN
	out = binary.BigEndian.AppendUint32(out, ttl)
	out = binary.BigEndian.AppendUint16(out, uint16(len(data)))
	return append(out, data...)
}

func makeResponse(id uint16, hostname string, port uint16) []byte {
	host := strings.TrimSuffix(hostname, ".") + ".local"
	instance := "dtit-" + strings.ToLower(strings.ReplaceAll(hostname, " ", "-")) + "." + serviceName
	ptr := encodeName(instance)
	srv := make([]byte, 6)
	binary.BigEndian.PutUint16(srv[0:2], 0)
	binary.BigEndian.PutUint16(srv[2:4], 0)
	binary.BigEndian.PutUint16(srv[4:6], port)
	srv = append(srv, encodeName(host)...)
	txt := []byte{}
	for _, value := range []string{"host=" + hostname, "port=" + stringPort(port), "proto=https", "version=1"} {
		if len(value) > 255 { continue }
		txt = append(txt, byte(len(value)))
		txt = append(txt, value...)
	}
	out := make([]byte, 12)
	binary.BigEndian.PutUint16(out[0:2], id)
	binary.BigEndian.PutUint16(out[2:4], 0x8400) // response + authoritative
	binary.BigEndian.PutUint16(out[6:8], 3)      // PTR, SRV, TXT answers
	out = append(out, rr(serviceName, 12, 120, ptr)...)
	out = append(out, rr(instance, 33, 120, srv)...)
	out = append(out, rr(instance, 16, 120, txt)...)
	return out
}

func stringPort(port uint16) string {
	if port == 0 { return "8787" }
	return fmtUint(uint64(port))
}

func fmtUint(v uint64) string {
	if v == 0 { return "0" }
	var b [20]byte
	i := len(b)
	for v > 0 { i--; b[i] = byte('0' + v%10); v /= 10 }
	return string(b[i:])
}

// Serve responds to DNS-SD PTR queries on the local multicast DNS group.
// It intentionally advertises no IP address or credentials; clients must
// resolve the certified hostname and validate HTTPS /api/health themselves.
func Serve(ctx context.Context, hostname string, port uint16) {
	hostname = strings.TrimSpace(hostname)
	if hostname == "" { return }
	group, err := net.ResolveUDPAddr("udp4", mdnsGroup)
	if err != nil { log.Printf("mDNS discovery: resolve group: %v", err); return }
	conn, err := net.ListenMulticastUDP("udp4", nil, group)
	if err != nil { log.Printf("mDNS discovery unavailable: %v", err); return }
	defer conn.Close()
	_ = conn.SetReadBuffer(64 * 1024)
	log.Printf("mDNS DNS-SD advertising %s on UDP 5353 (hostname only)", serviceName)
	buf := make([]byte, 1500)
	for {
		_ = conn.SetReadDeadline(time.Now().Add(2 * time.Second))
		n, addr, readErr := conn.ReadFromUDP(buf)
		if ctx.Err() != nil { return }
		if readErr != nil {
			if ne, ok := readErr.(net.Error); ok && ne.Timeout() { continue }
			log.Printf("mDNS discovery read: %v", readErr)
			continue
		}
		if n < 12 || binary.BigEndian.Uint16(buf[4:6]) == 0 { continue }
		// A query must contain the DNS-SD PTR service name. Ignore unrelated
		// multicast traffic and responses to avoid creating response loops.
		if binary.BigEndian.Uint16(buf[2:4])&0x8000 != 0 || !bytes.Contains(bytes.ToLower(buf[:n]), bytes.ToLower(encodeName(serviceName))) { continue }
		id := binary.BigEndian.Uint16(buf[0:2])
		response := makeResponse(id, hostname, port)
		if len(response) > 12 {
			if _, err := conn.WriteToUDP(response, addr); err != nil {
				log.Printf("mDNS discovery response: %v", err)
			}
		}
	}
}

func Hostname() string {
	name, err := os.Hostname()
	if err != nil { return "" }
	return strings.TrimSpace(name)
}
