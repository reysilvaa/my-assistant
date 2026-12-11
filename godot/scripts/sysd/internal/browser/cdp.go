package browser

import (
	"bufio"
	"crypto/rand"
	"crypto/sha1"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"
)

const CDPBase = "http://127.0.0.1:9222"
const WMClass = "WaifuBrowser"

type Tab struct {
	ID                   string `json:"id"`
	Type                 string `json:"type"`
	Title                string `json:"title"`
	URL                  string `json:"url"`
	WebSocketDebuggerURL string `json:"webSocketDebuggerUrl"`
}

func ProfileDir() string {
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".local", "share", "waifu-brave")
}

func HTTPJSON(path, method string) (any, error) {
	req, err := http.NewRequest(method, CDPBase+path, nil)
	if err != nil {
		return nil, err
	}
	client := &http.Client{Timeout: 3 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, err
	}
	var out any
	if err := json.Unmarshal(body, &out); err != nil {
		return nil, err
	}
	return out, nil
}

func CDPReady() bool {
	_, err := HTTPJSON("/json/version", "GET")
	return err == nil
}

func PageTabs() []Tab {
	req, err := http.NewRequest("GET", CDPBase+"/json/list", nil)
	if err != nil {
		return nil
	}
	client := &http.Client{Timeout: 2 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return nil
	}
	defer resp.Body.Close()
	var tabs []Tab
	if err := json.NewDecoder(resp.Body).Decode(&tabs); err != nil {
		return nil
	}
	var pages []Tab
	for _, t := range tabs {
		if t.Type == "page" {
			pages = append(pages, t)
		}
	}
	return pages
}

func EnsureCDP(ensureWS func(), moveToWS func()) error {
	if CDPReady() {
		return nil
	}
	ensureWS()
	var bin string
	for _, cand := range []string{"brave-browser", "brave", "google-chrome", "chromium"} {
		if p, err := exec.LookPath(cand); err == nil {
			bin = p
			break
		}
	}
	if bin == "" {
		return fmt.Errorf("no Chromium/Brave binary found")
	}
	prof := ProfileDir()
	_ = os.MkdirAll(prof, 0o755)
	cmd := exec.Command(bin,
		"--remote-debugging-port=9222",
		"--user-data-dir="+prof,
		"--class="+WMClass,
		"--new-window",
		"--no-first-run",
		"--no-default-browser-check",
		"about:blank",
	)
	cmd.Stdout = nil
	cmd.Stderr = nil
	if err := cmd.Start(); err != nil {
		return err
	}
	for range 30 {
		time.Sleep(250 * time.Millisecond)
		if CDPReady() {
			moveToWS()
			return nil
		}
	}
	return fmt.Errorf("brave CDP failed to start on :9222")
}

func WSCall(wsURL, method string, params map[string]any) (map[string]any, error) {
	u, err := url.Parse(wsURL)
	if err != nil {
		return nil, err
	}
	conn, err := net.DialTimeout("tcp", u.Host, 4*time.Second)
	if err != nil {
		return nil, err
	}
	defer conn.Close()
	_ = conn.SetDeadline(time.Now().Add(8 * time.Second))

	keyBytes := make([]byte, 16)
	_, _ = rand.Read(keyBytes)
	key := base64.StdEncoding.EncodeToString(keyBytes)
	path := u.RequestURI()
	reqStr := fmt.Sprintf("GET %s HTTP/1.1\r\nHost: %s\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n", path, u.Host, key)
	if _, err := conn.Write([]byte(reqStr)); err != nil {
		return nil, err
	}

	br := bufio.NewReader(conn)
	for {
		line, err := br.ReadString('\n')
		if err != nil {
			return nil, err
		}
		if line == "\r\n" || line == "\n" {
			break
		}
	}

	payload, _ := json.Marshal(map[string]any{"id": 1, "method": method, "params": params})
	if err := writeWSFrame(conn, payload); err != nil {
		return nil, err
	}

	deadline := time.Now().Add(8 * time.Second)
	for time.Now().Before(deadline) {
		opcode, data, err := readWSFrame(br)
		if err != nil {
			return nil, err
		}
		if opcode == 0x8 {
			break
		}
		if opcode == 0x9 {
			_ = writeWSCloseOrPong(conn, 0xA, data)
			continue
		}
		if opcode == 0x1 {
			var msg map[string]any
			if err := json.Unmarshal(data, &msg); err == nil {
				if id, ok := msg["id"].(float64); ok && int(id) == 1 {
					return msg, nil
				}
			}
		}
	}
	return map[string]any{}, nil
}

func writeWSFrame(w io.Writer, payload []byte) error {
	var hdr []byte
	hdr = append(hdr, 0x81)
	n := len(payload)
	if n < 126 {
		hdr = append(hdr, byte(0x80|n))
	} else if n < 65536 {
		hdr = append(hdr, 0x80|126)
		var b [2]byte
		binary.BigEndian.PutUint16(b[:], uint16(n))
		hdr = append(hdr, b[:]...)
	} else {
		hdr = append(hdr, 0x80|127)
		var b [8]byte
		binary.BigEndian.PutUint64(b[:], uint64(n))
		hdr = append(hdr, b[:]...)
	}
	var mask [4]byte
	_, _ = rand.Read(mask[:])
	hdr = append(hdr, mask[:]...)
	masked := make([]byte, n)
	for i := range n {
		masked[i] = payload[i] ^ mask[i%4]
	}
	if _, err := w.Write(hdr); err != nil {
		return err
	}
	_, err := w.Write(masked)
	return err
}

func writeWSCloseOrPong(w io.Writer, opcode byte, payload []byte) error {
	var mask [4]byte
	_, _ = rand.Read(mask[:])
	n := len(payload)
	hdr := []byte{0x80 | opcode, byte(0x80 | n)}
	hdr = append(hdr, mask[:]...)
	if _, err := w.Write(hdr); err != nil {
		return err
	}
	_, err := w.Write(payload)
	return err
}

func readWSFrame(r *bufio.Reader) (byte, []byte, error) {
	b1, err := r.ReadByte()
	if err != nil {
		return 0, nil, err
	}
	b2, err := r.ReadByte()
	if err != nil {
		return 0, nil, err
	}
	opcode := b1 & 0x0F
	length := int(b2 & 0x7F)
	if length == 126 {
		var ext [2]byte
		if _, err := io.ReadFull(r, ext[:]); err != nil {
			return 0, nil, err
		}
		length = int(binary.BigEndian.Uint16(ext[:]))
	} else if length == 127 {
		var ext [8]byte
		if _, err := io.ReadFull(r, ext[:]); err != nil {
			return 0, nil, err
		}
		length = int(binary.BigEndian.Uint64(ext[:]))
	}
	if b2&0x80 != 0 {
		var mask [4]byte
		if _, err := io.ReadFull(r, mask[:]); err != nil {
			return 0, nil, err
		}
		data := make([]byte, length)
		if _, err := io.ReadFull(r, data); err != nil {
			return 0, nil, err
		}
		for i := range length {
			data[i] ^= mask[i%4]
		}
		return opcode, data, nil
	}
	data := make([]byte, length)
	if _, err := io.ReadFull(r, data); err != nil {
		return 0, nil, err
	}
	return opcode, data, nil
}

func EvalJS(tab Tab, expr string, userGesture bool) any {
	if tab.WebSocketDebuggerURL == "" {
		return nil
	}
	res, err := WSCall(tab.WebSocketDebuggerURL, "Runtime.evaluate", map[string]any{
		"expression":    expr,
		"returnByValue": true,
		"userGesture":   userGesture,
	})
	if err != nil {
		return nil
	}
	r, _ := res["result"].(map[string]any)
	inner, _ := r["result"].(map[string]any)
	return inner["value"]
}

func FindTab(tabs []Tab, query string) *Tab {
	if len(tabs) == 0 {
		return nil
	}
	if query == "" {
		return &tabs[0]
	}
	if idx := parseInt(query); idx >= 1 && idx <= len(tabs) {
		return &tabs[idx-1]
	}
	q := strings.ToLower(query)
	for i := range tabs {
		if strings.Contains(strings.ToLower(tabs[i].Title), q) || strings.Contains(strings.ToLower(tabs[i].URL), q) {
			return &tabs[i]
		}
	}
	return nil
}

func parseInt(s string) int {
	n := 0
	if s == "" {
		return -1
	}
	for _, c := range s {
		if c < '0' || c > '9' {
			return -1
		}
		n = n*10 + int(c-'0')
	}
	return n
}

var _ = sha1.New
