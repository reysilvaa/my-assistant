package server

import (
	"encoding/json"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"sysd/internal/browser"
	"sysd/internal/desktop"
)

const maxJSONBodyBytes = 1 << 20

func decodeJSON(w http.ResponseWriter, r *http.Request, dst any) bool {
	r.Body = http.MaxBytesReader(w, r.Body, maxJSONBodyBytes)
	if err := json.NewDecoder(r.Body).Decode(dst); err != nil {
		http.Error(w, "bad json", http.StatusBadRequest)
		return false
	}
	return true
}

type execReq struct {
	Args []string `json:"args"`
}

func checkAuth(w http.ResponseWriter, r *http.Request) bool {
	if r.Header.Get("Origin") != "" {
		http.Error(w, "forbidden", http.StatusForbidden)
		return false
	}
	if tok := os.Getenv("SYSD_TOKEN"); tok != "" {
		if r.Header.Get("Authorization") != "Bearer "+tok {
			http.Error(w, "unauthorized", http.StatusUnauthorized)
			return false
		}
	}
	return true
}

func RunObserve(args []string) (string, int) {
	if len(args) == 0 {
		return desktop.Observe(false)
	}
	switch args[0] {
	case "--screenshot":
		out := filepath.Join(os.TempDir(), "waifu_screen.jpg")
		if len(args) > 1 && strings.TrimSpace(args[1]) != "" {
			out = args[1]
		}
		return desktop.Screenshot(out)
	case "--music":
		return desktop.MusicPlaying()
	case "--audio-level":
		return desktop.AudioLevel()
	case "--open-file":
		return desktop.OpenFile(strings.Join(args[1:], " "))
	case "--open":
		return desktop.OpenApp(strings.Join(args[1:], " "))
	case "--summon-window":
		desktop.SummonWindow(strings.Join(args[1:], " "))
		return "", 0
	case "--close":
		return desktop.CloseWindows(strings.Join(args[1:], " "))
	case "--minimize-all":
		return desktop.MinimizeAll()
	case "--minimize":
		return desktop.MinimizeWindow(strings.Join(args[1:], " "))
	case "--sleep":
		return desktop.SleepLaptop()
	case "--tg-msg":
		return SendTelegramText(strings.Join(args[1:], " "))
	case "--tg-screen":
		return SendTelegramScreen(strings.Join(args[1:], " "))
	case "--tg-selfie":
		return SendTelegramSelfie(strings.Join(args[1:], " "))
	case "--tg-vn":
		return SendTelegramVoice(args[1:])
	case "--duck":
		return desktop.DuckAudio()
	case "--unduck":
		return desktop.UnduckAudio()
	case "--snapshot":
		return desktop.Observe(true)
	case "--ghost":
		return desktop.GhostInput(args[1:])
	default:
		return desktop.Observe(false)
	}
}

func RunBrowse(args []string) (string, int) {
	return browser.RunBrowse(args, desktop.EnsureWorkspace, desktop.MoveToWaifuWorkspace)
}

func StartDaemon(addr string) error {
	sigCh := make(chan os.Signal, 1)
	signal.Notify(sigCh, syscall.SIGINT, syscall.SIGTERM)
	go func() {
		<-sigCh
		desktop.UnduckAudio()
		closeMCPClients()
		os.Exit(0)
	}()
	go startTelegramBridge()
	go func() {
		_ = getMemStore()
		if cfg, err := loadMergedMCPConfig(); err == nil {
			for name, sc := range cfg.Servers {
				if sc.Disabled {
					continue
				}
				go func(n string) {
					if c, err := loadMCPClient(n); err == nil {
						_, _ = listToolsCached(n, c)
					}
				}(name)
			}
		}
	}()
	mux := http.NewServeMux()
	mux.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
		_, _ = w.Write([]byte("ok"))
	})
	mux.HandleFunc("/browse", makeHandler(RunBrowse))
	mux.HandleFunc("/observe", makeHandler(RunObserve))
	mux.HandleFunc("/mcp/tools", handleMCPTools)
	mux.HandleFunc("/mcp/call", handleMCPCall)
	mux.HandleFunc("/memory/save", handleMemorySave)
	mux.HandleFunc("/memory/search", handleMemorySearch)
	mux.HandleFunc("/memory/delete", handleMemoryDelete)
	srv := &http.Server{
		Addr:              addr,
		Handler:           mux,
		ReadHeaderTimeout: 5 * time.Second,
		IdleTimeout:       60 * time.Second,
	}
	return srv.ListenAndServe()
}

func makeHandler(fn func([]string) (string, int)) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost {
			http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
			return
		}
		if !checkAuth(w, r) {
			return
		}
		var req execReq
		if !decodeJSON(w, r, &req) {
			return
		}
		out, code := fn(req.Args)
		if code != 0 {
			w.WriteHeader(http.StatusUnprocessableEntity)
		} else {
			w.WriteHeader(http.StatusOK)
		}
		_, _ = w.Write([]byte(out))
	}
}
