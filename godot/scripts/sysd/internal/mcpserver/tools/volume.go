package tools

import (
	"fmt"
	"strconv"
	"strings"

	"sysd/internal/desktop"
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
		switch strings.ToLower(ArgStr(args, "action")) {
		case "get":
			out, err := desktop.GetMasterVolume()
			if err != nil {
				return err.Error(), true
			}
			return out, false
		case "mute":
			if err := desktop.ToggleMasterMute(); err != nil {
				return err.Error(), true
			}
			return "toggled mute", false
		case "set":
			lvl, err := strconv.Atoi(ArgStr(args, "level"))
			if err != nil || lvl < 0 || lvl > 150 {
				return "invalid level (0-150)", true
			}
			if err := desktop.SetMasterVolume(lvl); err != nil {
				return err.Error(), true
			}
			return fmt.Sprintf("volume %d%%", lvl), false
		default:
			return "usage: action=get|set|mute", true
		}
	})
}
