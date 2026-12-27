package browser

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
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
	var base string
	if runtime.GOOS == "windows" {
		base = os.Getenv("LOCALAPPDATA")
	}
	if base == "" {
		home, _ := os.UserHomeDir()
		base = filepath.Join(home, ".local", "share")
	}
	cur := filepath.Join(base, "waifu-browser")
	old := filepath.Join(base, "waifu-brave")
	if _, err := os.Stat(cur); os.IsNotExist(err) {
		if _, errOld := os.Stat(old); errOld == nil {
			return old
		}
	}
	return cur
}

func isNonChromium(bin string) bool {
	low := strings.ToLower(filepath.Base(bin))
	for _, k := range []string{"firefox", "librewolf", "waterfox", "zen", "safari", "torbrowser"} {
		if strings.Contains(low, k) {
			return true
		}
	}
	return false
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

func defaultWindowsBrowser() string {
	out, err := exec.Command("powershell", "-NoProfile", "-Command",
		`$p=(Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoiceLatest\ProgId' -ErrorAction SilentlyContinue).ProgId; if(-not $p){ $p=(Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\https\UserChoice' -ErrorAction SilentlyContinue).ProgId }; if($p){ $c=(Get-ItemProperty "Registry::HKEY_CLASSES_ROOT\$p\shell\open\command" -ErrorAction SilentlyContinue).'(default)'; if($c -match '^"([^"]+)"'){ $matches[1] } elseif($c -match '^(\S+)'){ $matches[1] } }`).Output()
	if err != nil {
		return ""
	}
	p := strings.TrimSpace(string(out))
	if info, err := os.Stat(p); err == nil && !info.IsDir() {
		return p
	}
	return ""
}

func defaultLinuxBrowser() string {
	out, err := exec.Command("xdg-settings", "get", "default-web-browser").Output()
	if err != nil {
		return ""
	}
	desktop := strings.TrimSpace(string(out))
	if desktop == "" {
		return ""
	}
	home, _ := os.UserHomeDir()
	dirs := []string{
		filepath.Join(home, ".local", "share", "applications"),
		"/usr/local/share/applications",
		"/usr/share/applications",
	}
	for _, d := range dirs {
		data, err := os.ReadFile(filepath.Join(d, desktop))
		if err != nil {
			continue
		}
		for _, line := range strings.Split(string(data), "\n") {
			if strings.HasPrefix(line, "Exec=") {
				cmdLine := strings.TrimSpace(strings.TrimPrefix(line, "Exec="))
				var exe string
				if strings.HasPrefix(cmdLine, "\"") {
					if end := strings.Index(cmdLine[1:], "\""); end >= 0 {
						exe = cmdLine[1 : 1+end]
					}
				} else if fields := strings.Fields(cmdLine); len(fields) > 0 {
					exe = fields[0]
				}
				if exe == "" {
					continue
				}
				if strings.HasPrefix(exe, "/") {
					if info, err := os.Stat(exe); err == nil && !info.IsDir() {
						return exe
					}
				} else if p, err := exec.LookPath(exe); err == nil {
					return p
				}
			}
		}
	}
	return ""
}

func EnsureCDP(ensureWS func(), moveToWS func()) error {
	if CDPReady() {
		return nil
	}
	ensureWS()
	var bin string
	if envBin := strings.TrimSpace(os.Getenv("WAIFU_BROWSER")); envBin != "" {
		if info, err := os.Stat(envBin); err == nil && !info.IsDir() {
			bin = envBin
		}
	}
	if bin == "" && runtime.GOOS == "windows" {
		if b := defaultWindowsBrowser(); b != "" && !isNonChromium(b) {
			bin = b
		}
	}
	if bin == "" && runtime.GOOS == "linux" {
		if b := defaultLinuxBrowser(); b != "" && !isNonChromium(b) {
			bin = b
		}
	}
	if bin == "" {
		for _, cand := range []string{"brave-browser", "brave", "google-chrome", "chrome", "chromium", "msedge"} {
			if p, err := exec.LookPath(cand); err == nil {
				bin = p
				break
			}
		}
	}
	if bin == "" && runtime.GOOS == "windows" {
		localApp := os.Getenv("LOCALAPPDATA")
		progFiles := os.Getenv("ProgramFiles")
		progFiles86 := os.Getenv("ProgramFiles(x86)")
		winCands := []string{
			filepath.Join(progFiles, "BraveSoftware", "Brave-Browser", "Application", "brave.exe"),
			filepath.Join(localApp, "BraveSoftware", "Brave-Browser", "Application", "brave.exe"),
			filepath.Join(progFiles, "Google", "Chrome", "Application", "chrome.exe"),
			filepath.Join(progFiles86, "Google", "Chrome", "Application", "chrome.exe"),
			filepath.Join(localApp, "Google", "Chrome", "Application", "chrome.exe"),
			filepath.Join(progFiles86, "Microsoft", "Edge", "Application", "msedge.exe"),
			filepath.Join(progFiles, "Microsoft", "Edge", "Application", "msedge.exe"),
		}
		for _, p := range winCands {
			if info, err := os.Stat(p); err == nil && !info.IsDir() {
				bin = p
				break
			}
		}
	}
	if bin == "" {
		return fmt.Errorf("no default/Chromium browser found")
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
	return fmt.Errorf("browser CDP failed to start on :9222")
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
	if idx, err := strconv.Atoi(query); err == nil && idx >= 1 && idx <= len(tabs) {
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
