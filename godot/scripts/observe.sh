#!/usr/bin/env bash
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
  tabs=$(curl -fsS --max-time 0.4 http://127.0.0.1:9222/json/list 2>/dev/null | python3 -c 'import sys,json; ts=[t["title"][:45] for t in json.load(sys.stdin) if t.get("type")=="page"]; print(" ; ".join(ts[:5]))' 2>/dev/null || true)
  bat=$(cat /sys/class/power_supply/BAT*/capacity 2>/dev/null | head -n 1 || true)
  st=$(cat /sys/class/power_supply/BAT*/status 2>/dev/null | head -n 1 || true)
  ram=$(free 2>/dev/null | awk '/Mem:/{printf "%.0f%%", $3/$2*100}' || true)
  printf 'Time=%s | Bat=%s%%(%s) | RAM=%s | App=%s | Active=%s%s | BrowserTabs=%s' \
    "$t" "${bat:-?}" "${st:-?}" "${ram:-?}" "${app:-?}" "${act:-Desktop}" "${proj:+ | Proj=$proj}" "${tabs:-none}"
  exit 0
fi

cur=$(wmctrl -d 2>/dev/null | awk '$2=="*"{print $1; exit}')
wins=$(wmctrl -l 2>/dev/null | awk -v d="${cur:-0}" '$2==d {$1=$2=$3=""; print substr($0,4)}' | grep -v -i 'Desktop Waifu' | tail -n 5 | paste -sd ' | ' - || true)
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
printf 'App=%s | Active=%s%s || Ketikan: %s, klik=%s || Open: %s' \
  "${app:-?}" "${act:-Desktop}" "${proj:+ | Proj=$proj}" "$typ" "${clicks:-0}" "$wins"
