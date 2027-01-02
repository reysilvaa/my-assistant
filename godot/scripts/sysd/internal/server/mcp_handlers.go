package server

import (
	"encoding/json"
	"net/http"
	"os"
	"sort"
	"strings"
	"sync"
	"time"

	"sysd/internal/mcp"
)

type mcpCallReq struct {
	Server string         `json:"server"`
	Tool   string         `json:"tool"`
	Args   map[string]any `json:"args"`
}

type cachedTools struct {
	tools []mcp.Tool
	exp   time.Time
}

var (
	mcpMu         sync.Mutex
	mcpClients    = map[string]*mcp.Client{}
	mcpToolsCache = map[string]cachedTools{}
)

func listToolsCached(name string, c *mcp.Client) ([]mcp.Tool, error) {
	mcpMu.Lock()
	if ct, ok := mcpToolsCache[name]; ok && time.Now().Before(ct.exp) {
		mcpMu.Unlock()
		return ct.tools, nil
	}
	mcpMu.Unlock()
	tools, err := c.ListTools(name)
	if err != nil {
		return nil, err
	}
	mcpMu.Lock()
	mcpToolsCache[name] = cachedTools{tools: tools, exp: time.Now().Add(60 * time.Second)}
	mcpMu.Unlock()
	return tools, nil
}

func closeMCPClients() {
	mcpMu.Lock()
	defer mcpMu.Unlock()
	for _, c := range mcpClients {
		c.Close()
	}
}

func loadMergedMCPConfig() (mcp.Config, error) {
	merged := mcp.Config{Servers: map[string]mcp.ServerConfig{}}
	if def, err := mcp.LoadConfig(mcpDefaultsPath()); err == nil {
		for k, v := range def.Servers {
			merged.Servers[k] = v
		}
	}
	if custom, err := mcp.LoadConfig(mcpConfigPath()); err == nil {
		for k, v := range custom.Servers {
			if _, isDef := merged.Servers[k]; !isDef {
				merged.Servers[k] = v
			}
		}
	}
	return merged, nil
}

func loadMCPClient(name string) (*mcp.Client, error) {
	cfg, err := loadMergedMCPConfig()
	if err != nil {
		return nil, err
	}
	sc, ok := cfg.Servers[name]
	if !ok || sc.Disabled {
		mcpMu.Lock()
		if old, exists := mcpClients[name]; exists {
			old.Close()
			delete(mcpClients, name)
		}
		mcpMu.Unlock()
		return nil, os.ErrNotExist
	}
	mcpMu.Lock()
	defer mcpMu.Unlock()
	if c, ok := mcpClients[name]; ok {
		return c, nil
	}
	c := mcp.NewClient(sc)
	mcpClients[name] = c
	return c, nil
}

func handleMCPTools(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	if !checkAuth(w, r) {
		return
	}
	cfg, err := loadMergedMCPConfig()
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
		if tools, err := listToolsCached(name, c); err == nil {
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
	if !decodeJSON(w, r, &req) {
		return
	}
	if req.Server == "" || req.Tool == "" {
		http.Error(w, "bad json", http.StatusBadRequest)
		return
	}
	c, err := loadMCPClient(req.Server)
	if err != nil {
		var names []string
		if cfg, cerr := loadMergedMCPConfig(); cerr == nil {
			for k, v := range cfg.Servers {
				if !v.Disabled {
					names = append(names, k)
				}
			}
			sort.Strings(names)
		}
		writeJSON(w, http.StatusNotFound, map[string]any{
			"error":         "mcp server '" + req.Server + "' not found",
			"valid_servers": strings.Join(names, ", "),
		})
		return
	}
	res, err := c.CallTool(req.Tool, req.Args)
	if err != nil {
		out := map[string]any{"error": err.Error()}
		if tools, lerr := listToolsCached(req.Server, c); lerr == nil {
			for _, t := range tools {
				if t.Name == req.Tool && len(t.InputSchema) > 0 {
					out["schema"] = t.InputSchema
					break
				}
			}
		}
		writeJSON(w, http.StatusUnprocessableEntity, out)
		return
	}
	w.Header().Set("Content-Type", "application/json")
	_, _ = w.Write(res)
}
