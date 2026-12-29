package tools

func init() {
	Register(map[string]any{
		"name":        "telegram",
		"description": "Send Telegram updates (--tg-msg, --tg-screen, --tg-selfie, --tg-vn).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"flag": map[string]any{"type": "string", "description": "Flag: --tg-msg, --tg-screen, --tg-selfie, --tg-vn"},
				"args": map[string]any{"type": "array", "items": map[string]any{"type": "string"}},
			},
			"required": []string{"flag"},
		},
	}, RunObserveTool)
}
