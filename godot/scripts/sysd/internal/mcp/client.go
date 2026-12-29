package mcp

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"sync"
	"sync/atomic"
)

type ServerConfig struct {
	Command  string            `json:"command"`
	Args     []string          `json:"args"`
	Env      map[string]string `json:"env,omitempty"`
	Disabled bool              `json:"disabled,omitempty"`
}

type Config struct {
	Servers    map[string]ServerConfig `json:"servers"`
	MCPServers map[string]ServerConfig `json:"mcpServers"`
}

type Tool struct {
	Server      string          `json:"server"`
	Name        string          `json:"name"`
	Description string          `json:"description,omitempty"`
	InputSchema json.RawMessage `json:"inputSchema,omitempty"`
}

type rpcReq struct {
	JSONRPC string `json:"jsonrpc"`
	ID      int64  `json:"id,omitempty"`
	Method  string `json:"method"`
	Params  any    `json:"params,omitempty"`
}

type rpcResp struct {
	JSONRPC string          `json:"jsonrpc"`
	ID      int64           `json:"id"`
	Result  json.RawMessage `json:"result,omitempty"`
	Error   *struct {
		Code    int    `json:"code"`
		Message string `json:"message"`
	} `json:"error,omitempty"`
}

type Client struct {
	cfg     ServerConfig
	mu      sync.Mutex
	cmd     *exec.Cmd
	stdin   io.WriteCloser
	stdout  *bufio.Reader
	nextID  atomic.Int64
	started bool
}

func LoadConfig(path string) (Config, error) {
	b, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return defaultConfig(), nil
		}
		return Config{}, err
	}
	var cfg Config
	if err := json.Unmarshal(b, &cfg); err != nil {
		return Config{}, err
	}
	if cfg.Servers == nil {
		cfg.Servers = map[string]ServerConfig{}
	}
	for k, v := range cfg.MCPServers {
		if _, exists := cfg.Servers[k]; !exists {
			cfg.Servers[k] = v
		}
	}
	return cfg, nil
}

func defaultConfig() Config {
	exe, err := os.Executable()
	if err != nil || exe == "" {
		return Config{Servers: map[string]ServerConfig{}}
	}
	return Config{
		Servers: map[string]ServerConfig{
			"browser": {Command: exe, Args: []string{"mcp", "browser"}},
			"desktop": {Command: exe, Args: []string{"mcp", "desktop"}},
			"shell":   {Command: exe, Args: []string{"mcp", "shell"}},
		},
	}
}

func NewClient(cfg ServerConfig) *Client {
	return &Client{cfg: cfg}
}

func (c *Client) ensureStarted() error {
	if c.started && c.cmd != nil && c.cmd.Process != nil {
		return nil
	}
	cmd := exec.Command(c.cfg.Command, c.cfg.Args...)
	if len(c.cfg.Env) > 0 {
		env := os.Environ()
		for k, v := range c.cfg.Env {
			env = append(env, k+"="+v)
		}
		cmd.Env = env
	}
	stdin, err := cmd.StdinPipe()
	if err != nil {
		return err
	}
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		_ = stdin.Close()
		return err
	}
	if err := cmd.Start(); err != nil {
		_ = stdin.Close()
		return err
	}
	c.cmd = cmd
	c.stdin = stdin
	c.stdout = bufio.NewReader(stdout)
	c.started = true

	// Send MCP initialize handshake (best-effort)
	_, err = c.callLocked("initialize", map[string]any{
		"protocolVersion": "2024-11-05",
		"capabilities":    map[string]any{},
		"clientInfo":      map[string]any{"name": "anime-assist-sysd", "version": "1.0.0"},
	})
	if err != nil {
		c.closeLocked()
		return fmt.Errorf("mcp initialize failed: %w", err)
	}
	return nil
}

func (c *Client) closeLocked() {
	if c.stdin != nil {
		_ = c.stdin.Close()
	}
	if c.cmd != nil && c.cmd.Process != nil {
		_ = c.cmd.Process.Kill()
		_, _ = c.cmd.Process.Wait()
	}
	c.cmd = nil
	c.stdin = nil
	c.stdout = nil
	c.started = false
}

func (c *Client) callLocked(method string, params any) (json.RawMessage, error) {
	id := c.nextID.Add(1)
	b, err := json.Marshal(rpcReq{JSONRPC: "2.0", ID: id, Method: method, Params: params})
	if err != nil {
		return nil, err
	}
	if _, err := c.stdin.Write(append(b, '\n')); err != nil {
		return nil, err
	}
	for {
		line, err := c.stdout.ReadBytes('\n')
		if err != nil {
			return nil, err
		}
		var resp rpcResp
		if err := json.Unmarshal(line, &resp); err != nil {
			continue
		}
		if resp.ID != id {
			continue
		}
		if resp.Error != nil {
			return nil, fmt.Errorf("mcp error %d: %s", resp.Error.Code, resp.Error.Message)
		}
		return resp.Result, nil
	}
}

func (c *Client) Call(method string, params any) (json.RawMessage, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if err := c.ensureStarted(); err != nil {
		return nil, err
	}
	res, err := c.callLocked(method, params)
	if err != nil {
		c.closeLocked()
		return nil, err
	}
	return res, nil
}

func (c *Client) ListTools(serverName string) ([]Tool, error) {
	res, err := c.Call("tools/list", map[string]any{})
	if err != nil {
		return nil, err
	}
	var payload struct {
		Tools []Tool `json:"tools"`
	}
	if err := json.Unmarshal(res, &payload); err != nil {
		return nil, err
	}
	for i := range payload.Tools {
		payload.Tools[i].Server = serverName
	}
	return payload.Tools, nil
}

func (c *Client) CallTool(name string, args map[string]any) (json.RawMessage, error) {
	if args == nil {
		args = map[string]any{}
	}
	return c.Call("tools/call", map[string]any{"name": name, "arguments": args})
}

func (c *Client) Close() {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.closeLocked()
}
