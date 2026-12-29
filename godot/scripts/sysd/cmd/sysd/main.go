package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"strings"
	"time"

	"sysd/internal/mcpserver"
	"sysd/internal/server"
)

var (
	daemonAddr = func() string {
		if a := os.Getenv("SYSD_ADDR"); a != "" {
			return a
		}
		return "127.0.0.1:5056"
	}()
	daemonURL = "http://" + daemonAddr
)

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "Usage: sysd <daemon|browse|observe> [args...]")
		os.Exit(1)
	}
	sub := os.Args[1]
	args := os.Args[2:]

	switch sub {
	case "daemon", "--daemon":
		if err := server.StartDaemon(daemonAddr); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
	case "mcp":
		scope := ""
		if len(args) > 0 {
			scope = args[0]
		}
		if err := mcpserver.ServeStdio(scope, server.RunBrowse, server.RunObserve); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
	case "browse", "observe":
		if out, code, ok := tryDaemon("/"+sub, args); ok {
			if out != "" {
				fmt.Println(out)
			}
			os.Exit(code)
		}
		var out string
		var code int
		if sub == "browse" {
			out, code = server.RunBrowse(args)
		} else {
			out, code = server.RunObserve(args)
		}
		if out != "" {
			fmt.Println(out)
		}
		os.Exit(code)
	default:
		fmt.Fprintln(os.Stderr, "Unknown subcommand:", sub)
		os.Exit(1)
	}
}

func tryDaemon(endpoint string, args []string) (string, int, bool) {
	body, _ := json.Marshal(map[string]any{"args": args})
	client := &http.Client{Timeout: 65 * time.Second}
	req, err := http.NewRequest(http.MethodPost, daemonURL+endpoint, bytes.NewReader(body))
	if err != nil {
		return "", 0, false
	}
	req.Header.Set("Content-Type", "application/json")
	if tok := os.Getenv("SYSD_TOKEN"); tok != "" {
		req.Header.Set("Authorization", "Bearer "+tok)
	}
	resp, err := client.Do(req)
	if err != nil {
		// Only fallback to local exec if daemon is down, never duplicate an in-flight timed-out call
		if strings.Contains(err.Error(), "deadline exceeded") || strings.Contains(err.Error(), "Timeout") {
			return "daemon timeout", 1, true
		}
		return "", 0, false
	}
	defer resp.Body.Close()
	b, _ := io.ReadAll(resp.Body)
	code := 0
	if resp.StatusCode >= 400 {
		code = 1
	}
	return string(b), code, true
}
