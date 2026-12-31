package browser

import (
	"fmt"
	"net/url"
	"strings"
	"time"
)

func RunBrowse(args []string, ensureWS func(), moveToWS func()) (string, int) {
	if len(args) == 0 {
		return "Usage: sysd browse <open|search|youtube|tabs|tab|close-tab|play|pause|toggle|next|mute|fullscreen|read|back|forward|reload|scroll-down|scroll-up|new-tab|status> [arg]", 1
	}
	cmd := strings.ToLower(strings.TrimSpace(args[0]))
	arg := strings.TrimSpace(strings.Join(args[1:], " "))

	if cmd == "status" {
		if !CDPReady() {
			return "Browser not running", 0
		}
		tabs := PageTabs()
		if len(tabs) == 0 {
			return fmt.Sprintf("Running (%d tabs)", len(tabs)), 0
		}
		return fmt.Sprintf("Running (%d tabs): %s", len(tabs), tabs[0].Title), 0
	}

	if err := EnsureCDP(ensureWS, moveToWS); err != nil {
		return err.Error(), 1
	}
	tabs := PageTabs()

	switch cmd {
	case "tabs":
		if len(tabs) == 0 {
			return "No open tabs", 0
		}
		var lines []string
		for i, t := range tabs {
			lines = append(lines, fmt.Sprintf("[%d] %s (%s)", i+1, t.Title, t.URL))
		}
		return strings.Join(lines, "\n"), 0

	case "tab":
		t := FindTab(tabs, arg)
		if t == nil {
			return fmt.Sprintf("Tab not found: %s", arg), 1
		}
		_, _ = HTTPJSON("/json/activate/"+t.ID, "GET")
		return fmt.Sprintf("Switched to: %s (%s)", t.Title, t.URL), 0

	case "close-tab":
		t := FindTab(tabs, arg)
		if t == nil {
			return "No tab to close", 1
		}
		_, _ = HTTPJSON("/json/close/"+t.ID, "GET")
		return fmt.Sprintf("Closed: %s", t.Title), 0

	case "new-tab":
		target := NormalizeURL(arg)
		if target == "" {
			target = "about:blank"
		}
		_, _ = HTTPJSON("/json/new?"+url.QueryEscape(target), "PUT")
		return fmt.Sprintf("Opened new tab: %s", target), 0

	case "open", "search", "youtube":
		if arg == "" {
			return fmt.Sprintf("Missing argument for %s", cmd), 1
		}
		var targetURL, expectedSub, ytTitle string
		if cmd == "open" {
			targetURL = NormalizeURL(arg)
		} else if cmd == "search" {
			targetURL = "https://www.google.com/search?q=" + url.QueryEscape(arg)
		} else {
			ytURL, t := FetchYTVideo(arg)
			if ytURL != "" {
				targetURL = ytURL
				ytTitle = t
				if idx := strings.Index(ytURL, "v="); idx != -1 {
					v := ytURL[idx+2:]
					if amp := strings.Index(v, "&"); amp != -1 {
						v = v[:amp]
					}
					expectedSub = v
				}
			} else {
				targetURL = "https://www.youtube.com/results?search_query=" + url.QueryEscape(arg)
			}
		}

		var tab *Tab
		if cmd == "youtube" {
			for i := range tabs {
				if strings.Contains(strings.ToLower(tabs[i].URL), "youtube.com") {
					tab = &tabs[i]
					break
				}
			}
		}
		if tab == nil && len(tabs) > 0 && (cmd == "youtube" || strings.HasPrefix(tabs[0].URL, "about:blank")) {
			tab = &tabs[0]
		}

		if tab != nil {
			prevTitle := tab.Title
			_, _ = HTTPJSON("/json/activate/"+tab.ID, "GET")
			_, _ = WSCall(tab.WebSocketDebuggerURL, "Page.navigate", map[string]any{"url": targetURL})
			return finishOpenTab(cmd, *tab, targetURL, prevTitle, expectedSub, ytTitle), 0
		}

		created, _ := HTTPJSON("/json/new?"+url.QueryEscape(targetURL), "PUT")
		createdID := ""
		if m, ok := created.(map[string]any); ok {
			createdID, _ = m["id"].(string)
		}
		newTabs := PageTabs()
		if len(newTabs) > 0 {
			chosen := newTabs[0]
			for _, nt := range newTabs {
				if createdID != "" && nt.ID == createdID {
					chosen = nt
					break
				}
			}
			return finishOpenTab(cmd, chosen, targetURL, "", expectedSub, ytTitle), 0
		}
		return "Opened: " + targetURL, 0
	}

	if len(tabs) == 0 {
		return "No active tab", 1
	}
	var tab *Tab
	if cmd == "play" || cmd == "pause" || cmd == "toggle" || cmd == "next" || cmd == "mute" || cmd == "fullscreen" {
		for i := range tabs {
			if strings.Contains(strings.ToLower(tabs[i].URL), "youtube.com/watch") {
				tab = &tabs[i]
				break
			}
		}
		if tab == nil {
			tab = &tabs[0]
		}
	} else {
		tab = FindTab(tabs, arg)
		if tab == nil {
			tab = &tabs[0]
		}
	}

	switch cmd {
	case "play", "pause", "toggle":
		act := cmd
		st, _ := EvalJS(*tab, fmt.Sprintf(`(() => { const v = document.querySelector('video'); if (!v || (!v.src && !v.currentSrc)) return 'no-video'; if ('%s' === 'play') v.play(); else if ('%s' === 'pause') v.pause(); else v.paused ? v.play() : v.pause(); return v.paused ? 'paused' : 'playing'; })()`, act, act), true).(string)
		if st == "" {
			st = "ok"
		}
		return "Video: " + st, 0
	case "next":
		res, _ := EvalJS(*tab, "(() => { const b = document.querySelector('.ytp-next-button'); if (b) { b.click(); return 'next'; } return 'no-next'; })()", true).(string)
		if res == "" {
			res = "ok"
		}
		return "Video: " + res, 0
	case "mute":
		res, _ := EvalJS(*tab, "(() => { const v = document.querySelector('video'); if (!v) return 'no-video'; v.muted = !v.muted; return v.muted ? 'muted' : 'unmuted'; })()", true).(string)
		if res == "" {
			res = "ok"
		}
		return "Audio: " + res, 0
	case "fullscreen":
		res, _ := EvalJS(*tab, "(() => { const b = document.querySelector('.ytp-fullscreen-button'); if (b) { b.click(); return 'toggled'; } const v = document.querySelector('video'); if (v && v.requestFullscreen) { v.requestFullscreen(); return 'requested'; } return 'no-video'; })()", true).(string)
		if res == "" {
			res = "ok"
		}
		return "Fullscreen: " + res, 0
	case "read":
		return ReadTabSummary(*tab, tab.URL, "", "", ""), 0
	case "links":
		res, _ := EvalJS(*tab, `(() => { const out=[]; const seen=new Set(); document.querySelectorAll('a[href^="http"]').forEach(a=>{ const t=a.innerText.replace(/\s+/g,' ').trim(); if(t.length>2 && !seen.has(a.href) && out.length<10){ seen.add(a.href); out.push(t.slice(0,40)+' -> '+a.href.slice(0,90)); }}); return out.join(' | '); })()`, false).(string)
		if res == "" {
			return "No links found", 0
		}
		return "Links: " + res, 0
	case "back":
		EvalJS(*tab, "history.back()", false)
		return "Navigated back", 0
	case "forward":
		EvalJS(*tab, "history.forward()", false)
		return "Navigated forward", 0
	case "reload":
		EvalJS(*tab, "location.reload()", false)
		return "Reloaded tab", 0
	case "scroll-down":
		EvalJS(*tab, "window.scrollBy(0, 600)", false)
		return "Scrolled down", 0
	case "scroll-up":
		EvalJS(*tab, "window.scrollBy(0, -600)", false)
		return "Scrolled up", 0
	}
	return "Unknown command: " + cmd, 1
}

func finishOpenTab(cmd string, tab Tab, targetURL, prevTitle, expectedSub, ytTitle string) string {
	if cmd == "youtube" && strings.Contains(targetURL, "/watch") {
		EnsureYTPlaying(tab)
	}
	summary := ReadTabSummary(tab, targetURL, prevTitle, expectedSub, ytTitle)
	if cmd == "search" || cmd == "open" {
		if cmd == "search" && (strings.Contains(summary, "Lewati ke konten utama") || !strings.Contains(summary, "1. ")) {
			time.Sleep(1200 * time.Millisecond)
			summary = ReadTabSummary(tab, targetURL, prevTitle, expectedSub, ytTitle)
		}
		_, _ = HTTPJSON("/json/close/"+tab.ID, "GET")
	}
	return summary
}
