package server

import (
	"os"
	"path/filepath"
	"runtime"
)

func dataDir() string {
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
	return dir
}

func mcpConfigPath() string {
	if p := os.Getenv("MCP_CONFIG"); p != "" {
		return p
	}
	return filepath.Join(dataDir(), "mcp.json")
}

func mcpDefaultsPath() string {
	return filepath.Join(dataDir(), "mcp.defaults.json")
}

func memoryDBPath() string {
	if p := os.Getenv("MEMORY_DB"); p != "" {
		return p
	}
	return filepath.Join(dataDir(), "memory.jsonl")
}
