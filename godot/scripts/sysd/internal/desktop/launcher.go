//go:build !windows

package desktop

import (
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
)

var rxFieldCode = regexp.MustCompile(`%[fFuUdDnNickvm]`)

func openPath(p string) error {
	return exec.Command("xdg-open", p).Start()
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
	dirs := desktopDirs()

	bestScore := 0
	bestName := ""
	bestExec := ""
	for _, d := range dirs {
		matches, _ := filepath.Glob(filepath.Join(d, "*.desktop"))
		for _, fp := range matches {
			data, err := os.ReadFile(fp)
			if err != nil {
				continue
			}
			kv := parseDesktopEntry(string(data))
			if strings.EqualFold(kv["NoDisplay"], "true") || strings.EqualFold(kv["Hidden"], "true") {
				continue
			}
			execCmd := kv["Exec"]
			if execCmd == "" {
				continue
			}
			name := kv["Name"]
			base := strings.ToLower(strings.TrimSuffix(filepath.Base(fp), ".desktop"))
			nl := strings.ToLower(name)
			hay := strings.Join([]string{nl, base, strings.ToLower(kv["GenericName"]), strings.ToLower(kv["Keywords"]), strings.ToLower(kv["Categories"]), strings.ToLower(execCmd)}, " ")
			score := 0
			if nl == q || base == q {
				score = 100
			} else if strings.Contains(nl, q) || strings.Contains(base, q) {
				score = 80
			} else if len(tokens) > 0 && allTokensIn(tokens, hay) {
				score = 60
			}
			if score > bestScore {
				bestScore = score
				bestName = name
				if bestName == "" {
					bestName = base
				}
				bestExec = execCmd
			}
		}
	}

	if bestExec != "" {
		cleaned := strings.TrimSpace(rxFieldCode.ReplaceAllString(bestExec, ""))
		args := splitShellArgs(cleaned)
		if len(args) > 0 {
			_ = exec.Command(args[0], args[1:]...).Start()
			return "Opened: " + bestName, 0
		}
	}
	for _, c := range []string{q, strings.ReplaceAll(q, " ", "-"), strings.ReplaceAll(q, " ", "")} {
		if p, err := exec.LookPath(c); err == nil {
			_ = exec.Command(p).Start()
			return "Opened: " + c, 0
		}
	}
	return "App not found: " + query, 1
}

func desktopDirs() []string {
	home, _ := os.UserHomeDir()
	dataHome := os.Getenv("XDG_DATA_HOME")
	if dataHome == "" {
		dataHome = filepath.Join(home, ".local", "share")
	}
	dataDirs := os.Getenv("XDG_DATA_DIRS")
	if dataDirs == "" {
		dataDirs = "/usr/local/share:/usr/share"
	}
	out := []string{filepath.Join(dataHome, "applications")}
	for _, d := range filepath.SplitList(dataDirs) {
		if d != "" {
			out = append(out, filepath.Join(d, "applications"))
		}
	}
	return out
}

func parseDesktopEntry(raw string) map[string]string {
	out := map[string]string{}
	inEntry := false
	for _, line := range strings.Split(raw, "\n") {
		s := strings.TrimSpace(line)
		if strings.HasPrefix(s, "[") {
			inEntry = s == "[Desktop Entry]"
			continue
		}
		if !inEntry {
			continue
		}
		if k, v, ok := strings.Cut(s, "="); ok {
			if _, exists := out[k]; !exists {
				out[k] = strings.TrimSpace(v)
			}
		}
	}
	return out
}

func splitShellArgs(s string) []string {
	var args []string
	var cur strings.Builder
	var quote rune
	for _, r := range s {
		switch {
		case quote != 0:
			if r == quote {
				quote = 0
			} else {
				cur.WriteRune(r)
			}
		case r == '"' || r == '\'':
			quote = r
		case r == ' ' || r == '\t':
			if cur.Len() > 0 {
				args = append(args, cur.String())
				cur.Reset()
			}
		default:
			cur.WriteRune(r)
		}
	}
	if cur.Len() > 0 {
		args = append(args, cur.String())
	}
	return args
}
