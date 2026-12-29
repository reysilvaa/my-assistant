package tools

import (
	"fmt"
	"os/exec"
	"runtime"
	"strconv"
	"strings"
)

func init() {
	Register(map[string]any{
		"name":        "volume",
		"description": "Control system audio volume (action: get|set|mute, level: 0-100).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"action": map[string]any{"type": "string", "description": "get, set, or mute"},
				"level":  map[string]any{"type": "string", "description": "Volume percent 0-100 (for set)"},
			},
			"required": []string{"action"},
		},
	}, func(args map[string]any, _, _ Runner) (string, bool) {
		act := strings.ToLower(ArgStr(args, "action"))
		if runtime.GOOS == "windows" {
			return "volume control requires Linux wpctl/pactl", true
		}
		switch act {
		case "get":
			if out, err := exec.Command("wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@").Output(); err == nil {
				return strings.TrimSpace(string(out)), false
			}
			return "wpctl unavailable", true
		case "mute":
			if err := exec.Command("wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle").Run(); err != nil {
				return err.Error(), true
			}
			return "toggled mute", false
		case "set":
			lvl, err := strconv.Atoi(ArgStr(args, "level"))
			if err != nil || lvl < 0 || lvl > 150 {
				return "invalid level (0-150)", true
			}
			if err := exec.Command("wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", fmt.Sprintf("%d%%", lvl)).Run(); err != nil {
				return err.Error(), true
			}
			return fmt.Sprintf("volume %d%%", lvl), false
		default:
			return "usage: action=get|set|mute", true
		}
	})
}
