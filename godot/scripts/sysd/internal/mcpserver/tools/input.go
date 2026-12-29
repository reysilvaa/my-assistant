package tools

func init() {
	Register(map[string]any{
		"name":        "input",
		"description": "OS-level mouse & keyboard ghost input (move, click, type, key, scroll).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"args": map[string]any{"type": "array", "items": map[string]any{"type": "string"}, "description": "e.g. [\"click\",\"640\",\"360\",\"1\"]"},
			},
			"required": []string{"args"},
		},
	}, func(args map[string]any, _, runObserve Runner) (string, bool) {
		argv := append([]string{"--ghost"}, ArgStrList(args, "args")...)
		out, code := runObserve(argv)
		return out, code != 0
	})
}
