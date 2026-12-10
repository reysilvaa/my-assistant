#!/usr/bin/env python3
"""CDP-backed browser controller for Desktop Waifu (pure Python stdlib, zero deps)."""
import base64
import hashlib
import json
import os
import re
import socket
import struct
import subprocess
import sys
import time
import urllib.parse
import urllib.request

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")

CDP = "http://127.0.0.1:9222"
PROFILE = os.path.expanduser("~/.local/share/waifu-brave")
ASSISTANT_WS = 1  # 0-indexed XFCE workspace (Workspace 2)
WM_CLASS = "WaifuBrowser"


def ensure_workspace(ws=ASSISTANT_WS):
    try:
        out = subprocess.check_output(["wmctrl", "-d"], text=True, stderr=subprocess.DEVNULL)
        if len([l for l in out.splitlines() if l.strip()]) > ws:
            return
    except Exception:
        return
    if subprocess.run(
        ["xfconf-query", "-c", "xfwm4", "-p", "/general/workspace_count", "-s", str(ws + 1)],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    ).returncode != 0:
        subprocess.run(["wmctrl", "-n", str(ws + 1)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def is_waifu_window(pid_str, wm_class):
    if WM_CLASS.lower() in wm_class.lower():
        return True
    try:
        with open(f"/proc/{int(pid_str)}/cmdline", "rb") as f:
            return b"waifu-brave" in f.read()
    except Exception:
        return False


def move_to_workspace(ws=ASSISTANT_WS, retries=1):
    ensure_workspace(ws)
    for _ in range(retries):
        try:
            out = subprocess.check_output(["wmctrl", "-lxp"], text=True, stderr=subprocess.DEVNULL)
        except Exception:
            return
        found = False
        for line in out.splitlines():
            parts = line.split(None, 4)
            if len(parts) >= 4 and is_waifu_window(parts[2], parts[3]):
                found = True
                if parts[1] != str(ws):
                    subprocess.run(["wmctrl", "-i", "-r", parts[0], "-t", str(ws)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if found:
            return
        if retries > 1:
            time.sleep(0.2)


def http_json(path, method="GET"):
    req = urllib.request.Request(f"{CDP}{path}", method=method)
    with urllib.request.urlopen(req, timeout=3) as r:
        data = r.read().decode("utf-8", errors="ignore")
        return json.loads(data) if data.strip().startswith(("[", "{")) else data


def cdp_ready():
    try:
        http_json("/json/version")
        return True
    except Exception:
        return False


def ensure_cdp():
    if cdp_ready():
        move_to_workspace(ASSISTANT_WS, retries=1)
        return True
    browser = None
    for b in ("brave-browser", "google-chrome", "chromium"):
        if subprocess.run(["which", b], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
            browser = b
            break
    if not browser:
        return False
    ensure_workspace(ASSISTANT_WS)
    os.makedirs(PROFILE, exist_ok=True)
    subprocess.Popen(
        [
            browser,
            "--remote-debugging-port=9222",
            f"--user-data-dir={PROFILE}",
            f"--class={WM_CLASS}",
            "--no-first-run",
            "--no-default-browser-check",
        ],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        start_new_session=True,
    )
    for _ in range(25):
        time.sleep(0.2)
        if cdp_ready():
            move_to_workspace(ASSISTANT_WS, retries=15)
            return True
    return False


def page_tabs():
    return [t for t in http_json("/json/list") if t.get("type") == "page"]


def ws_call(ws_url, method, params=None):
    """Minimal RFC 6455 WebSocket client for a single CDP command."""
    u = urllib.parse.urlparse(ws_url)
    s = socket.create_connection((u.hostname, u.port or 80), timeout=5)
    key = base64.b64encode(os.urandom(16)).decode()
    path = u.path + (f"?{u.query}" if u.query else "")
    req = (
        f"GET {path} HTTP/1.1\r\n"
        f"Host: {u.hostname}:{u.port}\r\n"
        f"Upgrade: websocket\r\nConnection: Upgrade\r\n"
        f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n"
    )
    s.sendall(req.encode())
    resp = b""
    while b"\r\n\r\n" not in resp:
        resp += s.recv(4096)

    payload = json.dumps({"id": 1, "method": method, "params": params or {}}).encode()
    mask = os.urandom(4)
    header = bytearray([0x81])
    n = len(payload)
    if n < 126:
        header.append(0x80 | n)
    elif n < 65536:
        header.append(0x80 | 126)
        header.extend(struct.pack("!H", n))
    else:
        header.append(0x80 | 127)
        header.extend(struct.pack("!Q", n))
    header.extend(mask)
    masked = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
    s.sendall(bytes(header) + masked)

    def recv_exact(k):
        buf = b""
        while len(buf) < k:
            chunk = s.recv(k - len(buf))
            if not chunk:
                break
            buf += chunk
        return buf

    try:
        for _ in range(15):
            h = recv_exact(2)
            if len(h) < 2:
                break
            ln = h[1] & 0x7F
            if ln == 126:
                ln = struct.unpack("!H", recv_exact(2))[0]
            elif ln == 127:
                ln = struct.unpack("!Q", recv_exact(8))[0]
            body = recv_exact(ln).decode("utf-8", errors="ignore")
            msg = json.loads(body)
            if msg.get("id") == 1:
                return msg.get("result", {})
    except (TimeoutError, OSError, json.JSONDecodeError, struct.error):
        return {}
    finally:
        s.close()
    return {}


def eval_js(tab, expr, user_gesture=False):
    ws = tab.get("webSocketDebuggerUrl")
    if not ws:
        return ""
    params = {"expression": expr, "returnByValue": True}
    if user_gesture:
        params["userGesture"] = True
    res = ws_call(ws, "Runtime.evaluate", params)
    return res.get("result", {}).get("value", "")


def ensure_yt_playing(tab):
    js = """(() => {
        const v = document.querySelector('video');
        if (!v) return 'no_video';
        v.muted = false;
        if (v.paused) {
            const p = v.play();
            if (p && p.catch) p.catch(() => {});
            const btn = document.querySelector('.ytp-large-play-button, .ytp-play-button');
            if (btn && v.paused) btn.click();
        }
        return v.paused ? 'paused' : 'playing';
    })()"""
    for _ in range(4):
        st = str(eval_js(tab, js, user_gesture=True) or "")
        if st == "playing":
            return
        time.sleep(0.45)


def find_tab(tabs, query=""):
    if not tabs:
        return None
    if not query:
        return tabs[0]
    if query.isdigit():
        idx = int(query) - 1
        return tabs[idx] if 0 <= idx < len(tabs) else tabs[0]
    q = query.lower()
    for t in tabs:
        if q in t.get("title", "").lower() or q in t.get("url", "").lower():
            return t
    return None


def normalize_url(url):
    if re.match(r"^(file|javascript|data):", url, re.I):
        raise SystemExit("Blocked unsafe URL scheme")
    if not re.match(r"^https?://", url, re.I):
        url = "https://" + url
    return url


def fetch_yt_video(query):
    q = urllib.parse.quote_plus(query)
    req = urllib.request.Request(
        f"https://www.youtube.com/results?search_query={q}&sp=EgIQAQ%3D%3D",
        headers={
            "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36",
            "Accept-Language": "id-ID,id;q=0.9,en;q=0.8",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=5) as r:
            html = r.read().decode("utf-8", errors="ignore")
            stop = {"on", "of", "in", "to", "by", "at", "an", "is", "it", "the", "and", "for"}
            q_words = [
                w for w in re.findall(r"[^\W_]+", query.lower())
                if (not w.isascii()) or (len(w) > 1 and w not in stop)
            ]
            # Split per videoRenderer so each videoId pairs strictly with its own title
            cands = []
            for chunk in html.split('"videoRenderer":{"videoId":"')[1:10]:
                vid = chunk[:11]
                if not re.match(r"^[a-zA-Z0-9_-]{11}$", vid):
                    continue
                tm = re.search(r'"title":\{"runs":\[\{"text":"((?:[^"\\]|\\.)+)"', chunk[:2500])
                if tm:
                    try:
                        title = json.loads(f'"{tm.group(1)}"')
                    except Exception:
                        title = tm.group(1)
                    cands.append((vid, title))
            if cands:
                noise = ("how well do you know", "dance", "quiz", "reaction", "tutorial", "review", "unboxing", "bhs indonesia", "bahasa indonesia", "sub indo", "dub indo", "episode")
                want_noise = any(n in query.lower() for n in noise)
                best_id, best_title, best_score = cands[0][0], cands[0][1], -999
                for idx, (vid, title) in enumerate(cands[:6]):
                    tl = title.lower()
                    hits = sum(
                        1 for w in q_words
                        if (re.search(rf"\b{re.escape(w)}\b", tl) if w.isascii() else (w in tl))
                    )
                    score = hits * 2 - idx * 1.5
                    if not want_noise and any(n in tl for n in noise):
                        score -= 8
                    if hits > 0 and any(k in tl for k in ("official", "audio", "lyric", "lirik", "mix", "remix", "playlist", "live")):
                        score += 1
                    if score > best_score:
                        best_score, best_id, best_title = score, vid, title
                return f"https://www.youtube.com/watch?v={best_id}", best_title
            m = re.search(r'"videoId":"([a-zA-Z0-9_-]{11})"', html)
            if m:
                return f"https://www.youtube.com/watch?v={m.group(1)}", ""
    except Exception:
        pass
    return f"https://www.youtube.com/results?search_query={q}", ""


def read_tab_summary(tab, fallback_url="", prev_title="", expected_sub="", fallback_title=""):
    for _ in range(16):
        time.sleep(0.25)
        cur_url = str(eval_js(tab, "location.href") or "")
        if expected_sub and expected_sub not in cur_url:
            continue
        title = str(eval_js(tab, "document.title") or "").strip()
        if prev_title and title == prev_title:
            continue
        if title and title.lower() not in ("youtube", "about:blank", "new tab", "google search", "brave search"):
            body = str(eval_js(tab, "document.body ? Array.from(document.body.innerText.replace(/\\s+/g,' ')).slice(0,320).join('') : ''") or "").strip()
            if len(body) > 40:
                return f"Title: {title}" + f" | {body}"
    suffix = f" | Title: {fallback_title}" if fallback_title else ""
    return f"Opened {fallback_url or tab.get('url', '')}{suffix}"


def main():
    action = sys.argv[1] if len(sys.argv) > 1 else "status"
    arg = " ".join(sys.argv[2:]).strip()

    if not ensure_cdp():
        print("CDP unavailable")
        sys.exit(2)

    tabs = page_tabs()

    if action in ("status", "tabs"):
        if not tabs:
            print("No open tabs")
        else:
            lines = [f"[{i+1}] {t.get('title','(untitled)')[:60]}" for i, t in enumerate(tabs[:8])]
            print(" ; ".join(lines))

    elif action == "youtube":
        url, yt_title = fetch_yt_video(arg)
        vid = urllib.parse.parse_qs(urllib.parse.urlparse(url).query).get("v", [""])[0]
        yt_tab = find_tab(tabs, "youtube.com")
        if yt_tab:
            prev_title = str(yt_tab.get("title") or eval_js(yt_tab, "document.title") or "").strip()
            http_json(f"/json/activate/{yt_tab['id']}")
            nav = ws_call(yt_tab["webSocketDebuggerUrl"], "Page.navigate", {"url": url})
            if not nav:
                yt_tab = http_json(f"/json/new?{urllib.parse.quote(url, safe=':/?&=%')}", method="PUT")
            summary = read_tab_summary(yt_tab, url, prev_title=prev_title, expected_sub=vid, fallback_title=yt_title)
            ensure_yt_playing(yt_tab)
            print(summary)
        else:
            t = http_json(f"/json/new?{urllib.parse.quote(url, safe=':/?&=%')}", method="PUT")
            summary = read_tab_summary(t, url, expected_sub=vid, fallback_title=yt_title)
            ensure_yt_playing(t)
            print(summary)

    elif action == "open":
        if "youtube.com/results" in arg:
            q = urllib.parse.parse_qs(urllib.parse.urlparse(arg).query).get("search_query", [""])[0]
            url = fetch_yt_video(q)[0] if q else normalize_url(arg)
        else:
            url = normalize_url(arg)
        t = http_json(f"/json/new?{urllib.parse.quote(url, safe=':/?&=%')}", method="PUT")
        print(read_tab_summary(t))

    elif action == "search":
        url = f"https://search.brave.com/search?q={urllib.parse.quote_plus(arg)}"
        t = http_json(f"/json/new?{urllib.parse.quote(url, safe=':/?&=%')}", method="PUT")
        print(read_tab_summary(t))

    elif action == "new-tab":
        url = normalize_url(arg) if arg else "about:blank"
        http_json(f"/json/new?{urllib.parse.quote(url, safe=':/?&=%')}", method="PUT")
        print(f"Opened new tab: {url}")

    elif action == "close-tab":
        t = find_tab(tabs, arg)
        if t:
            http_json(f"/json/close/{t['id']}")
            print(f"Closed tab: {t.get('title','')[:50]}")
        else:
            print("No matching tab to close")

    elif action == "tab":
        t = find_tab(tabs, arg)
        if t:
            http_json(f"/json/activate/{t['id']}")
            print(f"Switched to: {t.get('title','')[:50]}")
        else:
            print("Tab not found")

    elif action in ("play", "pause", "toggle", "next", "mute"):
        t = find_tab(tabs, "youtube.com") or (tabs[0] if tabs else None)
        if not t:
            print("No tab open")
            return
        if action == "play":
            eval_js(t, "var v=document.querySelector('video'); if(v) v.play();")
            print("Playing video")
        elif action == "pause":
            eval_js(t, "var v=document.querySelector('video'); if(v) v.pause();")
            print("Paused video")
        elif action == "toggle":
            st = eval_js(t, "var v=document.querySelector('video'); if(v){if(v.paused){v.play();'playing'}else{v.pause();'paused'}}else{'none'}")
            print(f"Video {st}")
        elif action == "next":
            eval_js(t, "var b=document.querySelector('.ytp-next-button'); if(b) b.click();")
            print("Next video")
        elif action == "mute":
            eval_js(t, "var v=document.querySelector('video'); if(v) v.muted=!v.muted;")
            print("Toggled mute")

    elif action == "read":
        t = find_tab(tabs, arg)
        print(read_tab_summary(t) if t else "No tab open")

    elif action == "scroll-down":
        if tabs:
            eval_js(tabs[0], f"window.scrollBy(0, {int(arg or 600)});")
            print("Scrolled down")

    elif action == "scroll-up":
        if tabs:
            eval_js(tabs[0], f"window.scrollBy(0, -{int(arg or 600)});")
            print("Scrolled up")

    elif action == "back":
        if tabs:
            eval_js(tabs[0], "history.back();")
            print("Navigated back")

    elif action == "forward":
        if tabs:
            eval_js(tabs[0], "history.forward();")
            print("Navigated forward")

    elif action == "reload":
        if tabs:
            eval_js(tabs[0], "location.reload();")
            print("Reloaded page")

    else:
        print(f"Unknown action: {action}")


if __name__ == "__main__":
    main()
