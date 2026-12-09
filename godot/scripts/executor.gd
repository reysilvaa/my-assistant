class_name Executor
extends RefCounted

const BLOCKED_REGEX := [
	"(?i)\\brm\\s+[^\\n]*-[a-z]*r",
	"(?i)\\b(sudo|su|pkexec|doas)\\b",
	"(?i)\\b(mkfs|dd|shred|wipefs|fdisk|parted)\\b",
	"(?i)\\b(shutdown|reboot|poweroff|halt|init\\s+[06])\\b",
	"(?i)\\bsystemctl\\s+(poweroff|reboot|halt|stop|disable)\\b",
	"(?i)\\b(passwd|userdel|usermod|visudo|chown|chmod)\\b",
	"(?i)\\b(iptables|ufw|nft)\\b",
	"(?i)>\\s*/dev/(sd|nvme|hd|loop)",
	"(?i)\\|\\s*(ba)?sh\\b",
	"(?i)\\b(eval|exec)\\b",
	"(?i):\\(\\)\\s*\\{",
	"(?i)(/etc/shadow|/etc/passwd|\\.ssh/|id_rsa|\\.env\\b)",
	"(?i)\\b(killall|pkill\\s+-9|kill\\s+-9\\s+1\\b)",
]

static func is_dangerous(cmd: String) -> bool:
	var clean := cmd.strip_edges()
	if clean == "" or clean.length() > 600:
		return true
	for pat in BLOCKED_REGEX:
		var rx := RegEx.new()
		rx.compile(pat)
		if rx.search(clean) != null:
			return true
	return false

static func run(cmd: String) -> Dictionary:
	if is_dangerous(cmd):
		return {"ok": false, "blocked": true, "output": "Blocked dangerous command"}
	var out := []
	var wrapped := "export PATH=\"$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin:$PATH\"; " + cmd
	var code := OS.execute("timeout", PackedStringArray(["12s", "bash", "-c", wrapped]), out, true)
	var text := ("".join(out)).strip_edges()
	if code == 124:
		text = "Command timed out (12s)"
	elif text.length() > 350:
		text = text.substr(0, 350) + "..."
	return {"ok": code == 0, "blocked": false, "output": text}

static func run_async(cmd: String) -> bool:
	if is_dangerous(cmd):
		return false
	var wrapped := "export PATH=\"$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin:$PATH\"; " + cmd
	OS.create_process("bash", PackedStringArray(["-c", wrapped]))
	return true
