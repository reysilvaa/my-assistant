package mcp

import (
	"encoding/json"
	"strings"
	"testing"
)

func TestClientListAndCall(t *testing.T) {
	// Minimal mock JSON-RPC MCP server over stdio using python3
	script := `import sys, json
for line in sys.stdin:
    req = json.loads(line)
    m = req.get("method")
    rid = req.get("id")
    if m == "initialize":
        res = {"protocolVersion": "2024-11-05", "capabilities": {}, "serverInfo": {"name": "mock"}}
    elif m == "tools/list":
        res = {"tools": [{"name": "ping", "description": "pong test"}]}
    elif m == "tools/call":
        res = {"content": [{"type": "text", "text": "pong:" + str(req["params"]["arguments"].get("msg", ""))}]}
    else:
        res = {}
    sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": rid, "result": res}) + "\n")
    sys.stdout.flush()
`
	c := NewClient(ServerConfig{Command: "python3", Args: []string{"-c", script}})
	defer c.Close()

	tools, err := c.ListTools("mock")
	if err != nil {
		t.Fatalf("ListTools failed: %v", err)
	}
	if len(tools) != 1 || tools[0].Name != "ping" || tools[0].Server != "mock" {
		t.Fatalf("unexpected tools: %+v", tools)
	}

	raw, err := c.CallTool("ping", map[string]any{"msg": "hi"})
	if err != nil {
		t.Fatalf("CallTool failed: %v", err)
	}
	if !strings.Contains(string(raw), "pong:hi") {
		t.Fatalf("unexpected result: %s", string(raw))
	}
	var obj map[string]any
	if err := json.Unmarshal(raw, &obj); err != nil {
		t.Fatalf("invalid json result: %v", err)
	}
}
