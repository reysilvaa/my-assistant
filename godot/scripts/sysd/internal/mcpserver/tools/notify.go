package tools

import (
	"os/exec"
	"runtime"
	"strings"
)

func init() {
	Register(map[string]any{
		"name":        "notify",
		"description": "Show a native desktop notification (title, body).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"title": map[string]any{"type": "string", "description": "Notification title"},
				"body":  map[string]any{"type": "string", "description": "Notification message"},
			},
			"required": []string{"body"},
		},
	}, func(args map[string]any, _, _ Runner) (string, bool) {
		title := ArgStr(args, "title")
		if title == "" {
			title = "Chelsea"
		}
		body := ArgStr(args, "body")
		if body == "" {
			return "missing body", true
		}
		if runtime.GOOS == "windows" {
			t := strings.ReplaceAll(title, "'", "''")
			m := strings.ReplaceAll(body, "'", "''")
			ps := "Add-Type -AssemblyName System.Windows.Forms,System.Drawing; $n=New-Object System.Windows.Forms.NotifyIcon; $n.Icon=[System.Drawing.SystemIcons]::Information; $n.Visible=$true; $n.ShowBalloonTip(4000,'" + t + "','" + m + "','Info'); Start-Sleep -Milliseconds 300; $n.Dispose()"
			if err := exec.Command("powershell", "-NoProfile", "-Command", ps).Run(); err != nil {
				return err.Error(), true
			}
			return "notified", false
		}
		if err := exec.Command("notify-send", title, body).Run(); err != nil {
			return err.Error(), true
		}
		return "notified", false
	})
}
