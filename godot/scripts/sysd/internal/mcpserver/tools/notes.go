package tools

import (
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strings"

	"sysd/internal/memory"
)

func notesPath() string {
	if p := os.Getenv("MEMORY_DB"); p != "" {
		return p
	}
	var base string
	if runtime.GOOS == "windows" {
		base = os.Getenv("LOCALAPPDATA")
	} else if xdg := os.Getenv("XDG_DATA_HOME"); xdg != "" {
		base = xdg
	}
	if base == "" {
		home, _ := os.UserHomeDir()
		if runtime.GOOS == "windows" {
			base = filepath.Join(home, "AppData", "Local")
		} else {
			base = filepath.Join(home, ".local", "share")
		}
	}
	dir := filepath.Join(base, "anime-assist")
	_ = os.MkdirAll(dir, 0o700)
	return filepath.Join(dir, "memory.jsonl")
}

func init() {
	Register(map[string]any{
		"name":        "notes",
		"description": "Save or search quick personal notes/memory (action: save|search, text/query, tags).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"action": map[string]any{"type": "string", "description": "save or search"},
				"text":   map[string]any{"type": "string", "description": "Note text (save) or query (search)"},
				"tags":   map[string]any{"type": "string", "description": "Optional comma-separated tags"},
			},
			"required": []string{"action", "text"},
		},
	}, func(args map[string]any, _, _ Runner) (string, bool) {
		act := strings.ToLower(ArgStr(args, "action"))
		text := ArgStr(args, "text")
		s, err := memory.Open(notesPath())
		if err != nil {
			return err.Error(), true
		}
		switch act {
		case "save":
			if err := s.Save("note", text, ArgStr(args, "tags")); err != nil {
				return err.Error(), true
			}
			return "saved", false
		case "search":
			hits := s.Search(text, 8)
			if len(hits) == 0 {
				return "(no matches)", false
			}
			var lines []string
			for _, h := range hits {
				lines = append(lines, fmt.Sprintf("[%s] %s", h.Kind, h.Text))
			}
			return strings.Join(lines, "\n"), false
		default:
			return "usage: action=save|search", true
		}
	})
}
