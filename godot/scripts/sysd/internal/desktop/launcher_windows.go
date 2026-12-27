//go:build windows

package desktop

import (
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
)

func openPath(target string) error {
	cmd := exec.Command("rundll32", "url.dll,FileProtocolHandler", target)
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	return cmd.Start()
}

func OpenApp(query string) (string, int) {
	q := strings.ToLower(strings.TrimSpace(query))
	if q == "" {
		return "Missing app name", 1
	}
	if q == "browser" {
		_ = openPath("https://www.google.com")
		return "Opened: default browser", 0
	}
	if q == "file manager" || q == "files" || q == "folder" {
		home, _ := os.UserHomeDir()
		_ = openPath(home)
		return "Opened: file manager", 0
	}
	var tokens []string
	for _, t := range rxSplitSep.Split(q, -1) {
		if t != "" {
			tokens = append(tokens, t)
		}
	}

	// Search Windows Start Menu shortcuts (.lnk)
	var startDirs []string
	if appData := os.Getenv("APPDATA"); appData != "" {
		startDirs = append(startDirs, filepath.Join(appData, "Microsoft", "Windows", "Start Menu", "Programs"))
	}
	if progData := os.Getenv("ProgramData"); progData != "" {
		startDirs = append(startDirs, filepath.Join(progData, "Microsoft", "Windows", "Start Menu", "Programs"))
	}

	bestScore := 0
	bestName := ""
	bestPath := ""
	for _, d := range startDirs {
		_ = filepath.WalkDir(d, func(p string, entry fs.DirEntry, err error) error {
			if err != nil || entry.IsDir() {
				return nil
			}
			if !strings.EqualFold(filepath.Ext(p), ".lnk") {
				return nil
			}
			name := strings.TrimSuffix(entry.Name(), filepath.Ext(entry.Name()))
			nl := strings.ToLower(name)
			if strings.Contains(nl, "uninstall") {
				return nil
			}
			score := 0
			if nl == q {
				score = 100
			} else if strings.Contains(nl, q) {
				score = 80
			} else if len(tokens) > 0 && allTokensIn(tokens, nl) {
				score = 60
			}
			if score > bestScore {
				bestScore = score
				bestName = name
				bestPath = p
			}
			return nil
		})
	}

	if bestPath != "" {
		_ = openPath(bestPath)
		return "Opened: " + bestName, 0
	}

	for _, c := range []string{q, strings.ReplaceAll(q, " ", "-"), strings.ReplaceAll(q, " ", "")} {
		if p, err := exec.LookPath(c); err == nil {
			_ = openPath(p)
			return "Opened: " + c, 0
		}
	}
	return "App not found: " + query, 1
}
