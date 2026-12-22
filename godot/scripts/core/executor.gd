class_name Executor
extends RefCounted

const _PATH_PREFIX := "export PATH=\"$HOME/.local/bin:$HOME/.local/share/lerd/bin:/usr/local/bin:/usr/bin:/bin:$PATH\"; "
const _SCRUB_ENV := "unset RDHX_API_KEY RDHX_SANITIZED_API_KEY SANITATOR_API_KEY SANITATOR_HMAC_SECRET TELEGRAM_BOT_TOKEN DISCORD_BOT_TOKEN; "

# ponytail: regex denylist guards accidental destructive LLM commands; use OS sandbox if untrusted input matters
const BLOCKED_REGEX := [
	"(?i)\\brm\\s+[^\\n]*-[a-z]*r",
	"(?i)\\bfind\\s+[^\\n]*-delete\\b",
	"(?i)\\b(sudo|su|pkexec|doas)\\b",
	"(?i)\\b(mkfs|dd|shred|wipefs|fdisk|parted)\\b",
	"(?i)\\b(shutdown|reboot|poweroff|halt|init\\s+[06])\\b",
	"(?i)\\bsystemctl\\s+(poweroff|reboot|halt|stop|disable|enable|mask|start|restart|daemon-reload)\\b",
	"(?i)\\b(crontab|anacron|systemd-run|atq|atrm)\\b|(?i)(/etc/cron|/var/spool/cron|\\.config/autostart|\\.bashrc|\\.zshrc|\\.profile)",
	"(?i)\\b(passwd|userdel|usermod|visudo|chown|chmod)\\b",
	"(?i)\\b(iptables|ufw|nft)\\b",
	"(?i)>\\s*/dev/(sd|nvme|hd|loop)",
	"(?i)\\|\\s*(ba|z|da)?sh\\b|(?i)\\|\\s*(python3?|perl|ruby|node)\\b",
	"(?i)(?:^|[;&|]\\s*)(eval|exec|source)\\b",
	"(?i):\\(\\)\\s*\\{",
	"(?i)(/etc/shadow|/etc/passwd|\\.ssh\\b|id_rsa|id_ed25519|\\.env(?:\\s|$|['\";|&]))",
	"(?i)\\b(killall|pkill\\s+-9|kill\\s+-9\\s+1\\b)",
]

static var _blocked_rx: Array[RegEx] = []

static func is_dangerous(cmd: String) -> bool:
	var clean := cmd.strip_edges()
	if clean == "" or clean.length() > 2000:
		return true
	if _blocked_rx.is_empty():
		for pat in BLOCKED_REGEX:
			var rx := RegEx.new()
			rx.compile(pat)
			_blocked_rx.append(rx)
	for rx in _blocked_rx:
		if rx.search(clean) != null:
			return true
	return false

static func run(cmd: String) -> Dictionary:
	if is_dangerous(cmd):
		return {"ok": false, "code": -1, "blocked": true, "output": "Blocked dangerous command"}
	var out := []
	if OS.get_name() == "Windows":
		var sysd := ProjectSettings.globalize_path("res://scripts/system/sysd.exe")
		var ps_cmd := cmd.replace("observe.sh", "& '" + sysd + "' observe").replace("browse.sh", "& '" + sysd + "' browse")
		var code := OS.execute("powershell", PackedStringArray(["-NoProfile", "-Command", ps_cmd]), out, true)
		var text := ("".join(out)).strip_edges()
		if text.length() > 2400:
			text = text.substr(0, 2400) + "..."
		return {"ok": code == 0, "code": code, "blocked": false, "output": text}
	# Chesterton's Fence: Godot OS.execute(..., read_stderr=true) uses popen() on Linux,
	# which shell-expands $VAR/quotes in args. Base64 keeps argv strictly [A-Za-z0-9+/=].
	var wrapped := "set -o pipefail; " + _SCRUB_ENV + _PATH_PREFIX + cmd
	var limit := "65s" if cmd.contains("--tg-vn") else ("22s" if cmd.contains("browse.sh") else "15s")
	var b64 := Marshalls.utf8_to_base64(wrapped)
	var code := OS.execute("timeout", PackedStringArray(["-k", "3s", limit, "bash", "-c", "printf %s " + b64 + " | base64 -d | bash"]), out, true)
	var text := ("".join(out)).strip_edges()
	if code == 124:
		text = "Command timed out (%s)" % limit
	elif text.length() > 2400:
		text = text.substr(0, 2400) + "..."
	return {"ok": code == 0, "code": code, "blocked": false, "output": text}

static func run_async(cmd: String) -> bool:
	if is_dangerous(cmd):
		return false
	OS.create_process("bash", PackedStringArray(["-c", _SCRUB_ENV + _PATH_PREFIX + cmd]))
	return true
