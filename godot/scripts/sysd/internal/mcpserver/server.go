package mcpserver

import (
	"bufio"
	"encoding/json"
	"io"
	"os"
	"strings"

	"sysd/internal/mcpserver/tools"
)

type Runner = tools.Runner

type rpcReq struct {
	JSONRPC string          `json:"jsonrpc"`
	ID      any             `json:"id,omitempty"`
	Method  string          `json:"method"`
	Params  json.RawMessage `json:"params,omitempty"`
}

type rpcResp struct {
	JSONRPC string `json:"jsonrpc"`
	ID      any    `json:"id,omitempty"`
	Result  any    `json:"result,omitempty"`
	Error   *struct {
		Code    int    `json:"code"`
		Message string `json:"message"`
	} `json:"error,omitempty"`
}

var scopeTools = map[string][]string{
	"desktop": {"screen", "input", "telegram", "desktop", "clipboard", "notify", "volume"},
}

func ServeStdio(scope string, runBrowse, runObserve Runner) error {
	return Serve(os.Stdin, os.Stdout, scope, runBrowse, runObserve)
}

func toolsForScope(scope string) []map[string]any {
	scope = strings.ToLower(strings.TrimSpace(scope))
	if scope == "" || scope == "all" {
		return tools.Defs
	}
	names, ok := scopeTools[scope]
	if !ok {
		names = []string{scope}
	}
	allow := map[string]bool{}
	for _, n := range names {
		allow[n] = true
	}
	var out []map[string]any
	for _, t := range tools.Defs {
		if allow[t["name"].(string)] {
			out = append(out, t)
		}
	}
	return out
}

func scopeAllows(scope, tool string) bool {
	s := strings.ToLower(strings.TrimSpace(scope))
	if s == "" || s == "all" || tool == s {
		return true
	}
	for _, n := range scopeTools[s] {
		if n == tool {
			return true
		}
	}
	return false
}

func Serve(r io.Reader, w io.Writer, scope string, runBrowse, runObserve Runner) error {
	sc := bufio.NewScanner(r)
	sc.Buffer(make([]byte, 0, 64*1024), 4*1024*1024)
	enc := json.NewEncoder(w)
	allowed := toolsForScope(scope)
	srvName := "chelsea-mcp"
	if scope != "" && scope != "all" {
		srvName = "chelsea-" + scope
	}
	if scope == "" || scope == "all" || scope == "desktop" {
		go tools.WarmOCR()
	}

	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		if line == "" {
			continue
		}
		var req rpcReq
		if err := json.Unmarshal([]byte(line), &req); err != nil {
			continue
		}
		if req.ID == nil && strings.HasPrefix(req.Method, "notifications/") {
			continue
		}
		resp := rpcResp{JSONRPC: "2.0", ID: req.ID}
		switch req.Method {
		case "initialize":
			resp.Result = map[string]any{
				"protocolVersion": "2024-11-05",
				"capabilities":    map[string]any{"tools": map[string]any{}},
				"serverInfo":      map[string]any{"name": srvName, "version": "1.0.0"},
			}
		case "tools/list":
			resp.Result = map[string]any{"tools": allowed}
		case "tools/call":
			var p struct {
				Name      string         `json:"name"`
				Arguments map[string]any `json:"arguments"`
			}
			_ = json.Unmarshal(req.Params, &p)
			if scope != "" && scope != "all" && !scopeAllows(scope, p.Name) {
				valid := make([]string, 0, len(allowed))
				for _, t := range allowed {
					valid = append(valid, t["name"].(string))
				}
				resp.Result = map[string]any{
					"content": []map[string]any{{"type": "text", "text": "tool '" + p.Name + "' not in scope '" + scope + "'; valid tools: " + strings.Join(valid, ", ")}},
					"isError": true,
				}
				break
			}
			out, isErr := dispatchTool(p.Name, p.Arguments, runBrowse, runObserve)
			resp.Result = map[string]any{
				"content": []map[string]any{{"type": "text", "text": out}},
				"isError": isErr,
			}
		default:
			resp.Error = &struct {
				Code    int    `json:"code"`
				Message string `json:"message"`
			}{Code: -32601, Message: "method not found: " + req.Method}
		}
		if err := enc.Encode(resp); err != nil {
			return err
		}
	}
	return sc.Err()
}

func dispatchTool(name string, args map[string]any, runBrowse, runObserve Runner) (string, bool) {
	if fn, ok := tools.Handlers[name]; ok {
		return fn(args, runBrowse, runObserve)
	}
	if name == "desktop" {
		return tools.RunObserveTool(args, runBrowse, runObserve)
	}
	return "unknown tool: " + name, true
}
