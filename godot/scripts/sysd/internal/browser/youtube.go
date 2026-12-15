package browser

import (
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"time"
)

var (
	rxYTID    = regexp.MustCompile(`"videoId":"([a-zA-Z0-9_-]{11})"`)
	rxYTTitle = regexp.MustCompile(`"videoId":"([a-zA-Z0-9_-]{11})".*?"title":\{"runs":\[\{"text":"([^"\\]*(?:\\.[^"\\]*)*)"`)
)

func NormalizeURL(raw string) string {
	u := strings.TrimSpace(raw)
	if u != "" && !strings.HasPrefix(u, "http://") && !strings.HasPrefix(u, "https://") && !strings.HasPrefix(u, "about:") {
		return "https://" + u
	}
	return u
}

func FetchYTVideo(query string) (string, string) {
	u := "https://www.youtube.com/results?search_query=" + url.QueryEscape(query)
	req, err := http.NewRequest("GET", u, nil)
	if err != nil {
		return "", ""
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/124.0.0.0 Safari/537.36")
	req.Header.Set("Accept-Language", "en-US,en;q=0.9")
	client := &http.Client{Timeout: 6 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return "", ""
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 2<<20))
	if err != nil {
		return "", ""
	}
	html := string(body)

	var vid, title string
	if m := rxYTTitle.FindStringSubmatch(html); len(m) >= 3 {
		vid = m[1]
		title = strings.ReplaceAll(m[2], `\"`, `"`)
	} else {
		if m := rxYTID.FindStringSubmatch(html); len(m) >= 2 {
			vid = m[1]
		}
	}
	if vid != "" {
		return "https://www.youtube.com/watch?v=" + vid + "&autoplay=1", title
	}
	return "", ""
}

func EnsureYTPlaying(tab Tab) {
	js := `(() => {
		const v = document.querySelector('video');
		if (!v) return 'no-video';
		if (v.paused) {
			const b = document.querySelector('.ytp-play-button, .ytp-large-play-button');
			if (b) b.click();
			v.play().catch(() => {});
		}
		return v.paused ? 'paused' : 'playing';
	})()`
	for range 14 {
		time.Sleep(350 * time.Millisecond)
		st, _ := EvalJS(tab, js, true).(string)
		if st == "playing" {
			return
		}
	}
}

func ReadTabSummary(tab Tab, fallbackURL, prevTitle, expectedSub, fallbackTitle string) string {
	var title, curURL string
	for range 8 {
		t, _ := EvalJS(tab, "document.title", false).(string)
		u, _ := EvalJS(tab, "location.href", false).(string)
		title = strings.TrimSpace(t)
		curURL = strings.TrimSpace(u)
		if curURL == "" {
			curURL = fallbackURL
		}
		ready := title != "" && (prevTitle == "" || title != prevTitle) && (expectedSub == "" || strings.Contains(curURL, expectedSub))
		if ready {
			break
		}
		time.Sleep(350 * time.Millisecond)
	}
	if (title == "" || title == prevTitle) && fallbackTitle != "" {
		title = fallbackTitle
	}
	if title == "" {
		title = tab.Title
	}
	if curURL == "" {
		curURL = fallbackURL
	}
	jsExtract := `(() => {
		if (location.hostname.includes('google.') && location.pathname === '/search') {
			const items = [];
			document.querySelectorAll('h3').forEach(h => {
				if (items.length >= 5) return;
				const a = h.closest('a');
				const box = h.closest('div[data-snhf], div.g, div.MjjYud') || h.parentElement?.parentElement;
				const snip = box ? box.innerText.replace(/\s+/g, ' ').replace(h.innerText, '').trim().slice(0, 140) : '';
				if (h.innerText.trim()) items.push((items.length+1) + '. ' + h.innerText.trim() + (a ? ' [' + a.href.slice(0,80) + ']' : '') + (snip ? ' — ' + snip : ''));
			});
			if (items.length) return items.join(' | ').slice(0, 1100);
		}
		const root = document.querySelector('article, main, [role="main"]') || document.body;
		if (!root) return '';
		const clone = root.cloneNode(true);
		clone.querySelectorAll('script,style,nav,header,footer,aside,noscript,svg').forEach(e => e.remove());
		return clone.innerText.replace(/\s+/g, ' ').trim().slice(0, 1100);
	})()`
	raw, _ := EvalJS(tab, jsExtract, false).(string)
	if raw != "" {
		return fmt.Sprintf("Opened: %s (%s) | %s", title, curURL, raw)
	}
	return fmt.Sprintf("Opened: %s (%s)", title, curURL)
}
