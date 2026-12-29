package tools

func init() {
	Register(map[string]any{
		"name":        "apps",
		"description": "Manage apps, windows & power (--open, --open-file, --close, --minimize, --minimize-all, --sleep).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"flag": map[string]any{"type": "string", "description": "Flag: --open, --close, --minimize, --minimize-all, --sleep"},
				"args": map[string]any{"type": "array", "items": map[string]any{"type": "string"}},
			},
			"required": []string{"flag"},
		},
	}, RunObserveTool)
}
