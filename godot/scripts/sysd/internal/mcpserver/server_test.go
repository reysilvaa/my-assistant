package mcpserver

import (
	"bytes"
	"encoding/json"
	"strings"
	"testing"
)

func TestServeMCP(t *testing.T) {
	in := strings.Join([]string{
		`{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}`,
		`{"jsonrpc":"2.0","id":2,"method":"tools/list"}`,
		`{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"browser","arguments":{"action":"status"}}}`,
	}, "\n") + "\n"

	var out bytes.Buffer
	browse := func(args []string) (string, int) { return "mock:" + strings.Join(args, " "), 0 }
	observe := func(args []string) (string, int) { return "obs:" + strings.Join(args, " "), 0 }

	if err := Serve(strings.NewReader(in), &out, "browser", browse, observe); err != nil {
		t.Fatalf("Serve failed: %v", err)
	}
	lines := strings.Split(strings.TrimSpace(out.String()), "\n")
	if len(lines) != 3 {
		t.Fatalf("expected 3 responses, got %d: %s", len(lines), out.String())
	}
	var callResp map[string]any
	if err := json.Unmarshal([]byte(lines[2]), &callResp); err != nil {
		t.Fatalf("bad json: %v", err)
	}
	res := callResp["result"].(map[string]any)
	content := res["content"].([]any)[0].(map[string]any)["text"].(string)
	if content != "mock:status" {
		t.Fatalf("expected mock:status, got %q", content)
	}
}
