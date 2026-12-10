#!/usr/bin/env bash
if [ "${1:-}" = "--screenshot" ]; then
  out="${2:-}"
  [ -z "$out" ] && exit 2
  rm -f "$out"
  if command -v gnome-screenshot >/dev/null 2>&1 && gnome-screenshot -f "$out" 2>/dev/null && [ -s "$out" ]; then
    echo "$out"; exit 0
  elif command -v grim >/dev/null 2>&1 && grim "$out" 2>/dev/null && [ -s "$out" ]; then
    echo "$out"; exit 0
  elif command -v scrot >/dev/null 2>&1 && scrot "$out" 2>/dev/null && [ -s "$out" ]; then
    echo "$out"; exit 0
  elif command -v import >/dev/null 2>&1 && import -window root "$out" 2>/dev/null && [ -s "$out" ]; then
    echo "$out"; exit 0
  elif gdbus call --session --dest org.gnome.Shell.Screenshot --object-path /org/gnome/Shell/Screenshot --method org.gnome.Shell.Screenshot.Screenshot false false "$out" >/dev/null 2>&1 && [ -s "$out" ]; then
    echo "$out"; exit 0
  fi
  exit 1
fi

if [ "${1:-}" = "--music" ]; then
  if command -v wpctl >/dev/null 2>&1; then
    wpctl status 2>/dev/null | awk '
      /Streams:/ { in_s=1; next }
      in_s && /^(Video|Settings)/ { in_s=0 }
      in_s && /[0-9]+\. / && !/[<>]/ { app=$0; next }
      in_s && /playback_.*\[active\]/ {
        if (tolower(app) !~ /godot|piper|speech/) { found=1; exit }
      }
      END { print found ? 1 : 0 }
    '
    exit 0
  elif command -v pactl >/dev/null 2>&1; then
    pactl list sink-inputs 2>/dev/null | awk '
      /Sink Input #/ { corked=1; app="" }
      /Corked: no/ { corked=0 }
      /application\.name/ { app=tolower($0) }
      !corked && app != "" && app !~ /godot|piper|speech/ { found=1; exit }
      END { print found ? 1 : 0 }
    '
    exit 0
  elif command -v playerctl >/dev/null 2>&1; then
    playerctl status 2>/dev/null | grep -qi '^Playing$' && echo 1 || echo 0
    exit 0
  fi
  echo 0
  exit 0
fi

if [ "${1:-}" = "--open-file" ]; then
  shift
  q="$*"
  [ -z "$q" ] && { echo "Missing file name"; exit 1; }
  python3 - "$q" <<'PY'
import os, re, subprocess, sys

q = sys.argv[1].strip().lower()
tokens = [t for t in re.split(r"[\s._-]+", q) if t]
home = os.path.expanduser("~")
skip_dirs = {
    ".git", ".cache", ".local", ".config", ".npm", ".cargo", ".rustup",
    ".mozilla", ".steam", ".venv", "venv", "node_modules", "__pycache__",
    "target", "build", "dist", ".gradle", ".vscode", ".antigravity",
}
roots = [
    os.path.join(home, d)
    for d in ("Desktop", "Documents", "Downloads", "Pictures", "Videos", "Music", "Projects")
    if os.path.isdir(os.path.join(home, d))
]
roots.append(home)

best = None  # (score, mtime, path)
seen = set()
for root in roots:
    max_depth = 1 if root == home else 4
    base_depth = root.rstrip(os.sep).count(os.sep)
    for dirpath, dirnames, filenames in os.walk(root):
        depth = dirpath.rstrip(os.sep).count(os.sep) - base_depth
        dirnames[:] = [
            d for d in dirnames
            if not d.startswith(".") and d not in skip_dirs and depth < max_depth
        ]
        entries = [(f, False) for f in filenames] + [(d, True) for d in dirnames]
        for name, is_dir in entries:
            if name.startswith("."):
                continue
            full = os.path.join(dirpath, name)
            if full in seen:
                continue
            seen.add(full)
            nl = name.lower()
            stem = os.path.splitext(nl)[0]
            score = 0
            if nl == q or stem == q:
                score = 100
            elif q in nl:
                score = 80
            elif tokens and all(t in nl for t in tokens):
                score = 60
            if score > 0:
                if not is_dir:
                    score += 5
                try:
                    mt = os.path.getmtime(full)
                except OSError:
                    mt = 0.0
                cand = (score, mt, full)
                if best is None or cand > best:
                    best = cand

if best:
    path = best[2]
    subprocess.Popen(["xdg-open", path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    print(f"Opened file: {os.path.basename(path)}")
    sys.exit(0)

print(f"File not found: {sys.argv[1]}")
sys.exit(1)
PY
  exit $?
fi

if [ "${1:-}" = "--open" ]; then
  shift
  q="$*"
  [ -z "$q" ] && { echo "Missing app name"; exit 1; }
  python3 - "$q" <<'PY'
import glob, os, re, shlex, shutil, subprocess, sys

q = sys.argv[1].strip().lower()
aliases = {
    "vscode": "code", "vs code": "code", "visual studio code": "code",
    "browser": "brave", "file manager": "thunar", "files": "thunar",
    "folder": "thunar", "terminal": "xfce4-terminal", "kalkulator": "calculator",
    "wa": "whatsapp", "tg": "telegram",
}
q_alt = aliases.get(q, q)
tokens = [t for t in re.split(r"[\s_-]+", q_alt) if t]

dirs = [
    os.path.expanduser("~/.local/share/applications"),
    "/usr/local/share/applications",
    "/usr/share/applications",
    "/var/lib/flatpak/exports/share/applications",
    os.path.expanduser("~/.local/share/flatpak/exports/share/applications"),
    "/var/lib/snapd/desktop/applications",
]

best = None  # (score, name, exec_cmd, desktop_file)
for d in dirs:
    if not os.path.isdir(d):
        continue
    for fp in glob.glob(os.path.join(d, "*.desktop")):
        try:
            with open(fp, "r", encoding="utf-8", errors="ignore") as f:
                in_entry = False
                data = {}
                for line in f:
                    s = line.strip()
                    if s.startswith("["):
                        in_entry = (s == "[Desktop Entry]")
                        continue
                    if not in_entry or "=" not in s:
                        continue
                    k, v = s.split("=", 1)
                    if k not in data:
                        data[k] = v.strip()
        except OSError:
            continue
        if data.get("NoDisplay", "").lower() == "true" or data.get("Hidden", "").lower() == "true":
            continue
        exec_cmd = data.get("Exec", "")
        name = data.get("Name", "")
        if not exec_cmd:
            continue
        base = os.path.splitext(os.path.basename(fp))[0].lower()
        nl = name.lower()
        hay = " ".join([nl, base, data.get("GenericName", "").lower(), data.get("Keywords", "").lower(), exec_cmd.lower()])
        score = 0
        if nl == q or nl == q_alt or base == q or base == q_alt:
            score = 100
        elif q in nl or q_alt in nl or q in base or q_alt in base:
            score = 80
        elif tokens and all(t in hay for t in tokens):
            score = 60
        if score > 0 and (best is None or score > best[0]):
            best = (score, name or base, exec_cmd, fp)

if best:
    _, name, exec_cmd, _ = best
    cleaned = re.sub(r"%[fFuUdDnNickvm]", "", exec_cmd).strip()
    args = shlex.split(cleaned)
    if args:
        subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        print(f"Opened: {name}")
        sys.exit(0)

# Fallback: direct binary in PATH
for cand in [q_alt, q.replace(" ", "-"), q.replace(" ", "")]:
    exe = shutil.which(cand)
    if exe:
        subprocess.Popen([exe], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        print(f"Opened: {cand}")
        sys.exit(0)

print(f"App not found: {sys.argv[1]}")
sys.exit(1)
PY
  exit $?
fi

if [ "${1:-}" = "--summon-window" ]; then
  q="${2:-}"
  cur=$(wmctrl -d 2>/dev/null | awk '$2=="*"{print $1; exit}')
  wid=""
  waifu_id=""
  wx=""; wy=""; ww=""; wh=""
  while read -r id ws x y w h _host title; do
    if printf '%s' "$title" | grep -qi 'Desktop Waifu'; then
      waifu_id="$id"; wx="$x"; wy="$y"; ww="$w"; wh="$h"
      continue
    fi
    [ "$ws" != "${cur:-0}" ] && continue
    printf '%s' "$title" | grep -qiE '^(xfce4-panel|Desktop|DatetimeConky|Cloudflare One Client)' && continue
    if [ -n "$q" ] && printf '%s' "$title" | grep -qi -- "$q"; then
      wid="$id"
    elif [ -z "$q" ]; then
      wid="$id"
    fi
  done < <(wmctrl -lG 2>/dev/null)
  [ -z "$wid" ] && exit 0
  wmctrl -i -r "$wid" -b remove,maximized_vert,maximized_horz,hidden 2>/dev/null || true
  scr_w=$(xdotool getdisplaygeometry 2>/dev/null | awk '{print $1}')
  scr_h=$(xdotool getdisplaygeometry 2>/dev/null | awk '{print $2}')
  scr_w="${scr_w:-1366}"; scr_h="${scr_h:-768}"
  win_w=$((scr_w * 56 / 100)); win_h=$((scr_h * 68 / 100))
  if [ -n "$wx" ] && [ -n "$ww" ]; then
    cx=$((wx + ww / 2)); cy=$((wy + wh / 2))
    tx=$((cx - win_w / 2)); ty=$((cy - win_h / 2))
  else
    tx=$((scr_w - win_w - 60)); ty=$((scr_h - win_h - 80))
  fi
  [ "$tx" -lt 20 ] && tx=20
  [ "$ty" -lt 40 ] && ty=40
  [ $((tx + win_w)) -gt $((scr_w - 20)) ] && tx=$((scr_w - win_w - 20))
  [ $((ty + win_h)) -gt $((scr_h - 40)) ] && ty=$((scr_h - win_h - 40))
  wmctrl -i -a "$wid" 2>/dev/null || true
  wmctrl -i -r "$wid" -e "0,$tx,$ty,$win_w,$win_h" 2>/dev/null || true
  [ -n "$waifu_id" ] && wmctrl -i -r "$waifu_id" -b add,above 2>/dev/null || true
  exit 0
fi

if [ "${1:-}" = "--close" ]; then
  q="${2:-}"
  cur=$(wmctrl -d 2>/dev/null | awk '$2=="*"{print $1; exit}')
  closed=""
  while read -r wid ws _host title; do
    [ "$ws" != "${cur:-0}" ] && continue
    printf '%s' "$title" | grep -qiE '^(xfce4-panel|Desktop|DatetimeConky|Desktop Waifu|Cloudflare One Client)' && continue
    if [ "$q" = "all" ] || [ -z "$q" ] || printf '%s' "$title" | grep -qi -- "$q"; then
      wmctrl -i -c "$wid" 2>/dev/null && closed="${closed:+${closed}, }${title}"
    fi
  done < <(wmctrl -l 2>/dev/null)
  printf '%s' "${closed:+Closed: $closed}"
  [ -z "$closed" ] && printf 'No matching window'
  exit 0
fi

wid=$(xdotool getactivewindow 2>/dev/null || true)
act=$([ -n "$wid" ] && xdotool getwindowname "$wid" 2>/dev/null || true)
pid=$([ -n "$wid" ] && xdotool getwindowpid "$wid" 2>/dev/null || true)
app=$([ -n "$pid" ] && ps -p "$pid" -o comm= 2>/dev/null | tr -d ' ' || true)

# Wayland (Debian/Ubuntu GNOME/KDE/etc.) fallback via AT-SPI when xdotool is empty
tabs=$(curl -fsS --max-time 0.4 http://127.0.0.1:9222/json/list 2>/dev/null | python3 -c 'import sys,json; ts=[t["title"][:45] for t in json.load(sys.stdin) if t.get("type")=="page"]; print(" ; ".join(ts[:5]))' 2>/dev/null || true)

atspi_wins=""
if [ -z "$app" ] && [ -z "$act" ]; then
  atspi_out=$(WAIFU_TABS="$tabs" timeout 1.5s python3 -c '
import os, gi
gi.require_version("Atspi", "2.0")
from gi.repository import Atspi
skip = {"desktop waifu", "gnome-shell", "mutter", "xfce4-panel", "desktop", "datetimeconky"}
waifu_tabs = [t.strip().lower()[:30] for t in os.environ.get("WAIFU_TABS", "").split(";") if t.strip() and t.strip().lower() != "new tab"]
d = Atspi.get_desktop(0)
actives, opens = [], []
for i in range(d.get_child_count()):
    a = d.get_child_at_index(i)
    if not a:
        continue
    aname = (a.get_name() or "").strip()
    if not aname or aname.lower() in skip:
        continue
    apid = a.get_process_id()
    is_waifu_proc = False
    if apid > 0:
        try:
            with open(f"/proc/{apid}/cmdline", "rb") as f:
                is_waifu_proc = b"waifu-brave" in f.read()
        except Exception:
            pass
    for j in range(a.get_child_count()):
        w = a.get_child_at_index(j)
        if not w:
            continue
        wname = (w.get_name() or "").strip().replace("\n", " ")
        wl = wname.lower()
        if not wname or wl in skip or wl.startswith("desktop icons"):
            continue
        is_waifu_win = is_waifu_proc or any(wt in wl for wt in waifu_tabs)
        st = w.get_state_set()
        if not is_waifu_win and wname not in opens:
            opens.append(wname[:60])
        if st.contains(Atspi.StateType.ACTIVE):
            actives.append((is_waifu_win, aname, wname[:70], apid))
actives.sort(key=lambda x: x[0])
if actives:
    _, aname, wname, apid = actives[0]
    print(f"{aname}\t{wname}\t{apid}\t" + " | ".join(opens[:5]))
elif opens:
    print(f"\t{opens[0]}\t0\t" + " | ".join(opens[:5]))
' 2>/dev/null || true)
  if [ -n "$atspi_out" ]; then
    IFS=$'\t' read -r app act atspi_pid atspi_wins <<< "$atspi_out"
    [ "${atspi_pid:-0}" -gt 0 ] 2>/dev/null && pid="$atspi_pid"
  fi
fi

# Final fallback via ps when neither xdotool nor AT-SPI returned anything
if [ -z "$app" ] && [ -z "$act" ]; then
  open_apps=$(ps -u "$USER" -o comm= 2>/dev/null | grep -E '^(zed-editor|code|brave|chrome|chromium|firefox|gnome-terminal|kitty|alacritty|wezterm|nautilus|discord|telegram-desktop|slack|spotify|obsidian|postman|dbeaver|whatsapp-for-linux|whatsdesk)$' | sort -u | paste -sd ', ' - || true)
  ed_pid=$(pgrep -u "$USER" -f 'zed-editor|code' 2>/dev/null | head -n 1 || true)
  [ -n "$ed_pid" ] && pid="$ed_pid"
  [ -n "$open_apps" ] && app=$(printf '%s' "$open_apps" | cut -d',' -f1 | tr -d ' ') && act="$open_apps"
fi

proj=""
if [ -n "$pid" ] && [ -r "/proc/$pid/cwd" ]; then
  cwd=$(readlink -f "/proc/$pid/cwd" 2>/dev/null || true)
  if [ -n "$cwd" ] && [ "$cwd" != "$HOME" ] && [ "$cwd" != "/" ]; then
    br=$(git -C "$cwd" rev-parse --abbrev-ref HEAD 2>/dev/null || true)
    proj=$(basename "$cwd")${br:+($br)}
  fi
fi

if [ "${1:-}" = "--snapshot" ]; then
  t=$(date '+%H:%M')
  bat=$(cat /sys/class/power_supply/BAT*/capacity 2>/dev/null | head -n 1 || true)
  st=$(cat /sys/class/power_supply/BAT*/status 2>/dev/null | head -n 1 || true)
  ram=$(free 2>/dev/null | awk '/Mem:/{printf "%.0f%%", $3/$2*100}' || true)
  printf 'Time=%s | Bat=%s%%(%s) | RAM=%s | App=%s | Active=%s%s | BrowserTabs=%s' \
    "$t" "${bat:-?}" "${st:-?}" "${ram:-?}" "${app:-?}" "${act:-Desktop}" "${proj:+ | Proj=$proj}" "${tabs:-none}"
  exit 0
fi

cur=$(wmctrl -d 2>/dev/null | awk '$2=="*"{print $1; exit}')
wins=$(wmctrl -l 2>/dev/null | awk -v d="${cur:-0}" '$2==d {$1=$2=$3=""; print substr($0,4)}' | grep -v -i 'Desktop Waifu' | tail -n 5 | paste -sd ' | ' - || true)
[ -z "$wins" ] && wins="${atspi_wins:-${open_apps:-}}"
clicks=0
if [ "${XDG_SESSION_TYPE:-}" = "wayland" ]; then
  idle_ms=$(gdbus call --session --dest org.gnome.Mutter.IdleMonitor \
    --object-path /org/gnome/Mutter/IdleMonitor/Core \
    --method org.gnome.Mutter.IdleMonitor.GetIdletime 2>/dev/null | grep -oE '[0-9]+' | head -n 1 || true)
  if [ -z "$idle_ms" ]; then
    idle_s=$(gdbus call --session --dest org.freedesktop.ScreenSaver \
      --object-path /org/freedesktop/ScreenSaver \
      --method org.freedesktop.ScreenSaver.GetSessionIdleTime 2>/dev/null | grep -oE '[0-9]+' | head -n 1 || true)
    [ -n "$idle_s" ] && idle_ms=$((idle_s * 1000))
  fi
  if [ -n "$idle_ms" ]; then
    if [ "$idle_ms" -lt 2500 ]; then
      typ="lagi aktif ngetik/interaksi"
    elif [ "$idle_ms" -lt 10000 ]; then
      typ="baru saja aktif (idle $((idle_ms / 1000))d)"
    else
      typ="tidak mengetik (idle $((idle_ms / 1000))d)"
    fi
  else
    typ="tidak mengetik"
  fi
else
  ev=$(timeout 1.5s stdbuf -oL xinput test-xi2 --root 2>/dev/null || true)
  keys=$(printf '%s\n' "$ev" | grep -c 'RawKeyPress' || true)
  clicks=$(printf '%s\n' "$ev" | grep -c 'RawButtonPress' || true)
  if [ "${keys:-0}" -ge 6 ]; then
    typ="ngetik cepat (${keys} tombol/1.5d)"
  elif [ "${keys:-0}" -ge 1 ]; then
    typ="lagi ngetik (${keys} tombol/1.5d)"
  else
    typ="tidak mengetik"
  fi
fi
printf 'App=%s | Active=%s%s%s || Ketikan: %s, klik=%s || Open: %s' \
  "${app:-?}" "${act:-Desktop}" "${proj:+ | Proj=$proj}" "${tabs:+ | BrowserTabs=$tabs}" "$typ" "${clicks:-0}" "$wins"
