package desktop

import (
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"

	"sysd/internal/browser"
)

type obsData struct {
	app, act, proj, bat, batSt, ram, temp, topProc, typ string
	clicks                                              int
	wins                                                []string
}

func Observe(snapshot bool) (string, int) {
	d := collectObs(snapshot)
	var tabTitles []string
	for i, t := range browser.PageTabs() {
		if i >= 5 {
			break
		}
		tt := t.Title
		if len(tt) > 45 {
			tt = tt[:45]
		}
		tabTitles = append(tabTitles, tt)
	}
	tabs := strings.Join(tabTitles, " ; ")
	if d.app == "" {
		d.app = "?"
	}
	if d.act == "" {
		d.act = "Desktop"
	}
	projSeg := ""
	if d.proj != "" {
		projSeg = " | Proj=" + d.proj
	}
	if snapshot {
		if tabs == "" {
			tabs = "none"
		}
		extra := ""
		if d.temp != "" {
			extra += " | Temp=" + d.temp
		}
		if d.topProc != "" {
			extra += " | Top=" + d.topProc
		}
		return fmt.Sprintf("Time=%s | Bat=%s%%(%s) | RAM=%s%s | App=%s | Active=%s%s | BrowserTabs=%s",
			time.Now().Format("15:04"), d.bat, d.batSt, d.ram, extra, d.app, d.act, projSeg, tabs), 0
	}
	tabSeg := ""
	if tabs != "" {
		tabSeg = " | BrowserTabs=" + tabs
	}
	return fmt.Sprintf("App=%s | Active=%s%s%s || Ketikan: %s, klik=%d || Open: %s",
		d.app, d.act, projSeg, tabSeg, d.typ, d.clicks, strings.Join(d.wins, " | ")), 0
}

var rxSplitSep = regexp.MustCompile(`[\s._-]+`)

func allTokensIn(tokens []string, hay string) bool {
	for _, t := range tokens {
		if !strings.Contains(hay, t) {
			return false
		}
	}
	return true
}

func isProtectedTitle(tl string) bool {
	if strings.Contains(tl, "antigravity") || strings.Contains(tl, "callin?") {
		return true
	}
	for _, p := range []string{
		"xfce4-panel", "desktop", "datetimeconky", "cloudflare one client",
		"program manager", "windows input experience", "settings", "microsoft text input",
	} {
		if strings.HasPrefix(tl, p) {
			return true
		}
	}
	return false
}

func detectMusicVibe() string {
	var titles []string
	for _, t := range browser.PageTabs() {
		u := strings.ToLower(t.URL)
		if strings.Contains(u, "youtube.com") || strings.Contains(u, "music.") || strings.Contains(u, "spotify") || strings.Contains(u, "soundcloud") {
			titles = append(titles, strings.ToLower(t.Title))
		}
	}
	if len(titles) == 0 {
		for _, t := range listWindowTitles() {
			tl := strings.ToLower(t)
			if strings.Contains(tl, "youtube") || strings.Contains(tl, "spotify") || strings.Contains(tl, "music") {
				titles = append(titles, tl)
			}
		}
	}
	hay := strings.Join(titles, " ")
	for _, kw := range []string{"funkot", "jedag", "jedug", "dj ", "remix", "phonk", "edm", "hardstyle", "nightcore", "sped up", "speed up", "dubstep", "techno", "rave", "breakbeat", "bass boosted", "dnb", "drum and bass", "eurobeat"} {
		if strings.Contains(hay, kw) {
			return "hype"
		}
	}
	for _, kw := range []string{"nirvana", "rock", "metal", "punk", "grunge", "slipknot", "linkin park", "green day", "bmth", "foo fighters", "muse", "mcr", "guitar", "j-rock", "band"} {
		if strings.Contains(hay, kw) {
			return "rock"
		}
	}
	for _, kw := range []string{"sad", "galau", "sedih", "ballad", "acoustic", "akustik", "slowed", "reverb", "piano", "heartbreak", "lonely", "mellow", "melancholy"} {
		if strings.Contains(hay, kw) {
			return "sad"
		}
	}
	for _, kw := range []string{"lofi", "lo-fi", "chill", "jazz", "study", "ambient", "cafe", "bossa", "relax", "city pop", "sleep", "r&b", "rnb"} {
		if strings.Contains(hay, kw) {
			return "chill"
		}
	}
	return "upbeat"
}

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
		"AppData": true,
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
		_ = openPath(best.path)
		return "Opened file: " + filepath.Base(best.path), 0
	}
	return "File not found: " + query, 1
}
