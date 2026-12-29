package tools

func init() {
	Register(map[string]any{
		"name":        "browser",
		"description": "Browse & read web pages (search, open, read, links, tabs, tab, close-tab, new-tab, back, forward, reload, scroll-up, scroll-down, status).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"action": map[string]any{"type": "string", "description": "Browser action"},
				"arg":    map[string]any{"type": "string", "description": "Query, URL, or tab id"},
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
