package server

import (
	"encoding/json"
	"net/http"
	"os"
	"os/signal"
	"strings"
	"sync"
	"syscall"

	"sysd/internal/browser"
	"sysd/internal/desktop"
	"sysd/internal/mcp"
	"sysd/internal/memory"
)

type execReq struct {
	Args []string `json:"args"`
}

type memSaveReq struct {
	Kind string `json:"kind"`
	Text string `json:"text"`
	Tags string `json:"tags"`
}

type mcpCallReq struct {
	Server string         `json:"server"`
	Tool   string         `json:"tool"`
	Args   map[string]any `json:"args"`
}

var (
	mcpMu      sync.Mutex
	mcpClients = map[string]*mcp.Client{}
	memStore   *memory.Store
	memOnce    sync.Once
)

func getMemStore() *memory.Store {
	memOnce.Do(func() {
		p := os.Getenv("MEMORY_DB")
		if p == "" {
			p = "memory.jsonl"
		}
		if s, err := memory.Open(p); err == nil {
			memStore = s
		}
	})
	return memStore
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

func loadMCPClient(name string) (*mcp.Client, error) {
	mcpMu.Lock()
	defer mcpMu.Unlock()
	if c, ok := mcpClients[name]; ok {
		return c, nil
	}
	cfgPath := os.Getenv("MCP_CONFIG")
	if cfgPath == "" {
		cfgPath = "mcp.json"
	}
	cfg, err := mcp.LoadConfig(cfgPath)
	if err != nil {
		return nil, err
	}
	sc, ok := cfg.Servers[name]
	if !ok {
		return nil, os.ErrNotExist
	}
	c := mcp.NewClient(sc)
	mcpClients[name] = c
	return c, nil
}

func RunObserve(args []string) (string, int) {
	if len(args) == 0 {
		return desktop.Observe(false)
	}
	switch args[0] {
	case "--screenshot":
		out := ""
		if len(args) > 1 {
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
		mcpMu.Lock()
		for _, c := range mcpClients {
			c.Close()
		}
		mcpMu.Unlock()
		os.Exit(0)
	}()
	go startTelegramBridge()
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
	return http.ListenAndServe(addr, mux)
}

func handleMemorySave(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	if !checkAuth(w, r) {
		return
	}
	var req memSaveReq
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil || strings.TrimSpace(req.Text) == "" {
		http.Error(w, "bad json", http.StatusBadRequest)
		return
	}
	s := getMemStore()
	if s == nil {
		http.Error(w, "memory store unavailable", http.StatusInternalServerError)
		return
	}
	if err := s.Save(req.Kind, req.Text, req.Tags); err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write([]byte("ok"))
}

func handleMemorySearch(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	if !checkAuth(w, r) {
		return
	}
	s := getMemStore()
	if s == nil {
		http.Error(w, "memory store unavailable", http.StatusInternalServerError)
		return
	}
	hits := s.Search(r.URL.Query().Get("q"), 8)
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(map[string]any{"hits": hits})
}

func handleMCPTools(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	if !checkAuth(w, r) {
		return
	}
	cfgPath := os.Getenv("MCP_CONFIG")
	if cfgPath == "" {
		cfgPath = "mcp.json"
	}
	cfg, err := mcp.LoadConfig(cfgPath)
	if err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	all := []mcp.Tool{}
	for name := range cfg.Servers {
		c, err := loadMCPClient(name)
		if err != nil {
			continue
		}
		if tools, err := c.ListTools(name); err == nil {
			all = append(all, tools...)
		}
	}
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(map[string]any{"tools": all})
}

func handleMCPCall(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	if !checkAuth(w, r) {
		return
	}
	var req mcpCallReq
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil || req.Server == "" || req.Tool == "" {
		http.Error(w, "bad json", http.StatusBadRequest)
		return
	}
	c, err := loadMCPClient(req.Server)
	if err != nil {
		http.Error(w, "mcp server not found", http.StatusNotFound)
		return
	}
	res, err := c.CallTool(req.Tool, req.Args)
	if err != nil {
		http.Error(w, err.Error(), http.StatusUnprocessableEntity)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_, _ = w.Write(res)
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
		if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
			http.Error(w, "bad json", http.StatusBadRequest)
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
