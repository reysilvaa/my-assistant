package tools

func init() {
	Register(map[string]any{
		"name":        "screen",
		"description": "Read-only screen & audio state (--snapshot, --screenshot, --music).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"flag": map[string]any{"type": "string", "description": "Flag: --snapshot, --screenshot, --music"},
				"args": map[string]any{"type": "array", "items": map[string]any{"type": "string"}},
			},
			"required": []string{"flag"},
		},
	}, RunObserveTool)
}
