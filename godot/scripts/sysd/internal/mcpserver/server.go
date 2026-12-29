package mcpserver

import (
	"bufio"
	"context"
	"encoding/json"
	"io"
	"os"
	"os/exec"
	"runtime"
	"strings"
	"time"
)

type Runner func([]string) (string, int)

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

var toolDefs = []map[string]any{
	{
		"name":        "browser",
		"description": "Control browser & media (youtube, search, open, read, links, tabs, tab, close-tab, new-tab, play, pause, toggle, next, mute, fullscreen, back, forward, reload, scroll-up, scroll-down, status).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"action": map[string]any{"type": "string", "description": "Browser action"},
				"arg":    map[string]any{"type": "string", "description": "Optional query, URL, or tab id"},
			},
			"required": []string{"action"},
		},
	},
	{
		"name":        "desktop",
		"description": "Control desktop, windows, ghost input, and Telegram (--open, --open-file, --close, --minimize, --minimize-all, --sleep, --snapshot, --screenshot, --music, --ghost, --tg-msg, --tg-screen, --tg-selfie, --tg-vn).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"flag": map[string]any{"type": "string", "description": "Observe flag, e.g. --open, --snapshot, --ghost"},
				"args": map[string]any{"type": "array", "items": map[string]any{"type": "string"}, "description": "Optional arguments"},
			},
			"required": []string{"flag"},
		},
	},
	{
		"name":        "shell",
		"description": "Run a non-interactive shell command (15s timeout).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"cmd": map[string]any{"type": "string", "description": "Command to execute"},
			},
			"required": []string{"cmd"},
		},
	},
}

func ServeStdio(scope string, runBrowse, runObserve Runner) error {
	return Serve(os.Stdin, os.Stdout, scope, runBrowse, runObserve)
}

func toolsForScope(scope string) []map[string]any {
	scope = strings.ToLower(strings.TrimSpace(scope))
	if scope == "" || scope == "all" {
		return toolDefs
	}
	var out []map[string]any
	for _, t := range toolDefs {
		if t["name"] == scope {
			out = append(out, t)
		}
	}
	return out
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
			if scope != "" && scope != "all" && p.Name != scope {
				resp.Result = map[string]any{
					"content": []map[string]any{{"type": "text", "text": "tool not enabled in scope: " + scope}},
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
	str := func(k string) string {
		if v, ok := args[k].(string); ok {
			return strings.TrimSpace(v)
		}
		return ""
	}
	switch name {
	case "browser":
		act := str("action")
		if act == "" {
			return "missing action", true
		}
		argv := []string{act}
		if a := str("arg"); a != "" {
			argv = append(argv, a)
		}
		out, code := runBrowse(argv)
		return out, code != 0
	case "desktop":
		flag := str("flag")
		if flag == "" {
			return "missing flag", true
		}
		argv := []string{flag}
		if raw, ok := args["args"].([]any); ok {
			for _, item := range raw {
				if s, ok := item.(string); ok {
					argv = append(argv, s)
				}
			}
		}
		out, code := runObserve(argv)
		return out, code != 0
	case "shell":
		cmdStr := str("cmd")
		if cmdStr == "" {
			return "missing cmd", true
		}
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()
		var c *exec.Cmd
		if runtime.GOOS == "windows" {
			c = exec.CommandContext(ctx, "powershell", "-NoProfile", "-Command", cmdStr)
		} else {
			c = exec.CommandContext(ctx, "bash", "-c", cmdStr)
		}
		b, err := c.CombinedOutput()
		out := strings.TrimSpace(string(b))
		if len(out) > 2400 {
			out = out[:2400] + "..."
		}
		return out, err != nil
	default:
		return "unknown tool: " + name, true
	}
}
