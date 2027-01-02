package tools

import (
	"context"
	"os"
	"os/exec"
	"runtime"
	"strings"
	"time"
)

var scrubKeys = map[string]bool{
	"RDHX_API_KEY": true, "RDHX_SANITIZED_API_KEY": true,
	"SANITATOR_API_KEY": true, "SANITATOR_HMAC_SECRET": true,
	"TELEGRAM_BOT_TOKEN": true, "DISCORD_BOT_TOKEN": true, "SYSD_TOKEN": true,
}

func scrubbedEnv() []string {
	var out []string
	for _, kv := range os.Environ() {
		if k, _, ok := strings.Cut(kv, "="); ok && scrubKeys[k] {
			continue
		}
		out = append(out, kv)
	}
	return out
}

func init() {
	Register(map[string]any{
		"name":        "shell",
		"description": "Run a non-interactive shell command (15s timeout, secrets scrubbed; set watch=true for async long jobs with desktop notify).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"cmd":   map[string]any{"type": "string", "description": "Command to execute"},
				"watch": map[string]any{"type": "boolean", "description": "Run async (10m timeout) and notify on completion"},
				"label": map[string]any{"type": "string", "description": "Short label for watch notification"},
			},
			"required": []string{"cmd"},
		},
	}, func(args map[string]any, _, _ Runner) (string, bool) {
		cmdStr := ArgStr(args, "cmd")
		if cmdStr == "" {
			return "missing cmd", true
		}
		if w, _ := args["watch"].(bool); w {
			label := ArgStr(args, "label")
			if label == "" {
				label = cmdStr
				if len(label) > 40 {
					label = label[:40]
				}
			}
			go func() {
				ctx, cancel := context.WithTimeout(context.Background(), 10*time.Minute)
				defer cancel()
				c := exec.CommandContext(ctx, "bash", "-c", cmdStr)
				if runtime.GOOS == "windows" {
					c = exec.CommandContext(ctx, "powershell", "-NoProfile", "-Command", cmdStr)
				}
				c.Env = scrubbedEnv()
				b, err := c.CombinedOutput()
				tail := strings.TrimSpace(string(b))
				if len(tail) > 160 {
					tail = tail[len(tail)-160:]
				}
				status := "✓"
				if err != nil {
					status = "✗"
				}
				if runtime.GOOS != "windows" {
					_ = exec.Command("notify-send", "Chelsea: "+label+" "+status, tail).Run()
				}
			}()
			return "Watching in background: " + label, false
		}
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()
		var c *exec.Cmd
		if runtime.GOOS == "windows" {
			c = exec.CommandContext(ctx, "powershell", "-NoProfile", "-Command", cmdStr)
		} else {
			c = exec.CommandContext(ctx, "bash", "-c", cmdStr)
		}
		c.Env = scrubbedEnv()
		b, err := c.CombinedOutput()
		out := strings.TrimSpace(string(b))
		if len(out) > 2400 {
			out = out[:2400] + "..."
		}
		return out, err != nil
	})
}
