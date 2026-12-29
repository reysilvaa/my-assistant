package tools

import (
	"os/exec"
	"runtime"
	"strings"
)

func init() {
	Register(map[string]any{
		"name":        "clipboard",
		"description": "Read or write clipboard text (action: get|set, text).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"action": map[string]any{"type": "string", "description": "get or set"},
				"text":   map[string]any{"type": "string", "description": "Text to copy (for set)"},
			},
			"required": []string{"action"},
		},
	}, func(args map[string]any, _, _ Runner) (string, bool) {
		act := strings.ToLower(ArgStr(args, "action"))
		switch act {
		case "get":
			var c *exec.Cmd
			if runtime.GOOS == "windows" {
				c = exec.Command("powershell", "-NoProfile", "-Command", "Get-Clipboard")
			} else if _, err := exec.LookPath("wl-paste"); err == nil {
				c = exec.Command("wl-paste", "-n")
			} else {
				c = exec.Command("xclip", "-o", "-selection", "clipboard")
			}
			b, err := c.Output()
			if err != nil {
				return err.Error(), true
			}
			out := string(b)
			if len(out) > 2400 {
				out = out[:2400] + "..."
			}
			return out, false
		case "set":
			text := ArgStr(args, "text")
			var c *exec.Cmd
			if runtime.GOOS == "windows" {
				esc := strings.ReplaceAll(text, "'", "''")
				c = exec.Command("powershell", "-NoProfile", "-Command", "Set-Clipboard -Value '"+esc+"'")
			} else if _, err := exec.LookPath("wl-copy"); err == nil {
				c = exec.Command("wl-copy")
				c.Stdin = strings.NewReader(text)
			} else {
				c = exec.Command("xclip", "-selection", "clipboard")
				c.Stdin = strings.NewReader(text)
			}
			if err := c.Run(); err != nil {
				return err.Error(), true
			}
			return "copied", false
		default:
			return "usage: action=get|set", true
		}
	})
}
