package tools

import (
	"os"
	"strings"
)

func init() {
	Register(map[string]any{
		"name":        "files",
		"description": "Read-only file access (action: list|read, path).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"action": map[string]any{"type": "string", "description": "list or read"},
				"path":   map[string]any{"type": "string", "description": "Directory or file path"},
			},
			"required": []string{"action", "path"},
		},
	}, func(args map[string]any, _, _ Runner) (string, bool) {
		act := strings.ToLower(ArgStr(args, "action"))
		p := ArgStr(args, "path")
		if p == "" {
			return "missing path", true
		}
		switch act {
		case "list":
			entries, err := os.ReadDir(p)
			if err != nil {
				return err.Error(), true
			}
			var lines []string
			for i, e := range entries {
				if i >= 60 {
					lines = append(lines, "...")
					break
				}
				name := e.Name()
				if e.IsDir() {
					name += "/"
				}
				lines = append(lines, name)
			}
			return strings.Join(lines, "\n"), false
		case "read":
			b, err := os.ReadFile(p)
			if err != nil {
				return err.Error(), true
			}
			out := string(b)
			if len(out) > 2400 {
				out = out[:2400] + "..."
			}
			return out, false
		default:
			return "usage: action=list|read", true
		}
	})
}
