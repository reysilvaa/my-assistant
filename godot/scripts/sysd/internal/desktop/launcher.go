package desktop

import (
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
)

var (
	rxFieldCode = regexp.MustCompile(`%[fFuUdDnNickvm]`)
	rxSplitSep  = regexp.MustCompile(`[\s._-]+`)
)

func OpenFile(query string) (string, int) {
	q := strings.ToLower(strings.TrimSpace(query))
	if q == "" {
		return "Missing file name", 1
	}
	var tokens []string
	for _, t := range rxSplitSep.Split(q, -1) {
		if t != "" {
			tokens = append(tokens, t)
		}
	}
	home, _ := os.UserHomeDir()
	skip := map[string]bool{
		".git": true, ".cache": true, ".local": true, ".config": true, ".npm": true,
		".cargo": true, ".rustup": true, ".mozilla": true, ".steam": true, ".venv": true,
		"venv": true, "node_modules": true, "__pycache__": true, "target": true,
		"build": true, "dist": true, ".gradle": true, ".vscode": true, ".antigravity": true,
	}
	var roots []string
	for _, d := range []string{"Desktop", "Documents", "Downloads", "Pictures", "Videos", "Music", "Projects"} {
		p := filepath.Join(home, d)
		if info, err := os.Stat(p); err == nil && info.IsDir() {
			roots = append(roots, p)
		}
	}
	roots = append(roots, home)

	type cand struct {
		score int
		mtime int64
		path  string
	}
	var best *cand
	seen := map[string]bool{}

	for _, root := range roots {
		maxDepth := 4
		if root == home {
			maxDepth = 1
		}
		baseDepth := strings.Count(strings.TrimRight(root, string(os.PathSeparator)), string(os.PathSeparator))
		_ = filepath.WalkDir(root, func(p string, d fs.DirEntry, err error) error {
			if err != nil {
				return nil
			}
			name := d.Name()
			if p != root && strings.HasPrefix(name, ".") {
				if d.IsDir() {
					return filepath.SkipDir
				}
				return nil
			}
			if d.IsDir() && p != root {
				if skip[name] {
					return filepath.SkipDir
				}
				depth := strings.Count(strings.TrimRight(p, string(os.PathSeparator)), string(os.PathSeparator)) - baseDepth
				if depth > maxDepth {
					return filepath.SkipDir
				}
			}
			if p == root || seen[p] {
				return nil
			}
			seen[p] = true
			nl := strings.ToLower(name)
			stem := strings.TrimSuffix(nl, filepath.Ext(nl))
			score := 0
			if nl == q || stem == q {
				score = 100
			} else if strings.Contains(nl, q) {
				score = 80
			} else if len(tokens) > 0 && allTokensIn(tokens, nl) {
				score = 60
			}
			if score > 0 {
				if !d.IsDir() {
					score += 5
				}
				var mt int64
				if info, e := d.Info(); e == nil {
					mt = info.ModTime().Unix()
				}
				if best == nil || score > best.score || (score == best.score && mt > best.mtime) {
					best = &cand{score: score, mtime: mt, path: p}
				}
			}
			return nil
		})
	}

	if best != nil {
		_ = exec.Command("xdg-open", best.path).Start()
		return "Opened file: " + filepath.Base(best.path), 0
	}
	return "File not found: " + query, 1
}

func OpenApp(query string) (string, int) {
	q := strings.ToLower(strings.TrimSpace(query))
	if q == "" {
		return "Missing app name", 1
	}
	aliases := map[string]string{
		"vscode": "code", "vs code": "code", "visual studio code": "code",
		"browser": "brave", "file manager": "thunar", "files": "thunar",
		"folder": "thunar", "terminal": "xfce4-terminal", "kalkulator": "calculator",
		"wa": "whatsapp", "tg": "telegram",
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
	home, _ := os.UserHomeDir()
	dirs := []string{
		filepath.Join(home, ".local/share/applications"),
		"/usr/local/share/applications",
		"/usr/share/applications",
		"/var/lib/flatpak/exports/share/applications",
		filepath.Join(home, ".local/share/flatpak/exports/share/applications"),
		"/var/lib/snapd/desktop/applications",
	}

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
			hay := strings.Join([]string{nl, base, strings.ToLower(kv["GenericName"]), strings.ToLower(kv["Keywords"]), strings.ToLower(execCmd)}, " ")
			score := 0
			if nl == q || nl == qAlt || base == q || base == qAlt {
				score = 100
			} else if strings.Contains(nl, q) || strings.Contains(nl, qAlt) || strings.Contains(base, q) || strings.Contains(base, qAlt) {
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
	for _, c := range []string{qAlt, strings.ReplaceAll(q, " ", "-"), strings.ReplaceAll(q, " ", "")} {
		if p, err := exec.LookPath(c); err == nil {
			_ = exec.Command(p).Start()
			return "Opened: " + c, 0
		}
	}
	return "App not found: " + query, 1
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

func allTokensIn(tokens []string, hay string) bool {
	for _, t := range tokens {
		if !strings.Contains(hay, t) {
			return false
		}
	}
	return true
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
