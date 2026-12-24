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
	cmd := exec.Command("cmd", "/c", "start", "", target)
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	return cmd.Start()
}

func OpenApp(query string) (string, int) {
	q := strings.ToLower(strings.TrimSpace(query))
	if q == "" {
		return "Missing app name", 1
	}
	aliases := map[string]string{
		"vscode": "code", "vs code": "code", "visual studio code": "code",
		"browser": "brave", "file manager": "explorer", "files": "explorer",
		"folder": "explorer", "terminal": "wt", "kalkulator": "calc",
		"calculator": "calc", "notepad": "notepad", "wa": "whatsapp", "tg": "telegram",
	}
	qAlt := q
	if v, ok := aliases[q]; ok {
		qAlt = v
	}
	var tokens []string
	for _, t := range rxSplitSep.Split(qAlt, -1) {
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
			if nl == q || nl == qAlt {
				score = 100
			} else if strings.Contains(nl, q) || strings.Contains(nl, qAlt) {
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

	for _, c := range []string{qAlt, strings.ReplaceAll(q, " ", "-"), strings.ReplaceAll(q, " ", "")} {
		if p, err := exec.LookPath(c); err == nil {
			_ = openPath(p)
			return "Opened: " + c, 0
		}
	}
	return "App not found: " + query, 1
}
