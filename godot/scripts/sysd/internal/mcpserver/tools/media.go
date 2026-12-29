package tools

func init() {
	Register(map[string]any{
		"name":        "media",
		"description": "Play/control music & video (youtube, play, pause, toggle, next, mute, fullscreen).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"action": map[string]any{"type": "string", "description": "Media action"},
				"arg":    map[string]any{"type": "string", "description": "Song/video query"},
			},
			"required": []string{"action"},
		},
	}, func(args map[string]any, runBrowse, _ Runner) (string, bool) {
		act := ArgStr(args, "action")
		if act == "" {
			return "missing action", true
		}
		argv := []string{act}
		if a := ArgStr(args, "arg"); a != "" {
			argv = append(argv, a)
		}
		out, code := runBrowse(argv)
		return out, code != 0
	})
}
