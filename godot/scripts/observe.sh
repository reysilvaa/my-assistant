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
