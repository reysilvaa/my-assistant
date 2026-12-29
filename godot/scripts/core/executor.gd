class_name Executor
extends RefCounted

const _PATH_PREFIX := "export PATH=\"$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin:$PATH\"; "
const _SCRUB_ENV := "unset RDHX_API_KEY RDHX_SANITIZED_API_KEY SANITATOR_API_KEY SANITATOR_HMAC_SECRET TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID DISCORD_BOT_TOKEN DISCORD_USER_ID DISCORD_VOICE_CHANNEL_ID SANITATOR_URL; "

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
	"(?i)\\b(remove-item\\s+[^\\n]*-recurse|iex\\b|invoke-expression\\b|stop-computer\\b|restart-computer\\b|reg\\s+(add|delete)\\b|schtasks\\b)",
]

static var _blocked_rx: Array[RegEx] = []
static var _rx_obs: RegEx
static var _rx_brw: RegEx

static func run_dir() -> String:
	if OS.get_name() == "Windows":
		var t := OS.get_environment("TEMP")
		return t if t != "" else "C:/Windows/Temp"
	var d := OS.get_environment("XDG_RUNTIME_DIR")
	return d if d != "" else "/tmp"

static func _sysd(sub: String, args: PackedStringArray = PackedStringArray(), out: Array = []) -> int:
	var bin := ProjectSettings.globalize_path("res://scripts/system/sysd.exe" if OS.get_name() == "Windows" else "res://scripts/system/sysd")
	if not FileAccess.file_exists(bin):
		return -1
	return OS.execute(bin, PackedStringArray([sub]) + args, out)

static func observe(args: PackedStringArray = PackedStringArray(), out: Array = []) -> int:
	return _sysd("observe", args, out)

static func browse(args: PackedStringArray = PackedStringArray(), out: Array = []) -> int:
	return _sysd("browse", args, out)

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

static func _to_ps_cmd(cmd: String) -> String:
	var sysd := ProjectSettings.globalize_path("res://scripts/system/sysd.exe")
	if _rx_obs == null:
		_rx_obs = RegEx.new()
		_rx_obs.compile("(?:[^\\s\"']*[\\\\/])?observe\\.sh\\b")
		_rx_brw = RegEx.new()
		_rx_brw.compile("(?:[^\\s\"']*[\\\\/])?browse\\.sh\\b")
	var ps_cmd := _rx_obs.sub(cmd, "& '" + sysd + "' observe", true)
	ps_cmd = _rx_brw.sub(ps_cmd, "& '" + sysd + "' browse", true)
	var ns_shim := "function notify-send($t,$m=''){ Add-Type -AssemblyName System.Windows.Forms,System.Drawing; $n=New-Object System.Windows.Forms.NotifyIcon; $n.Icon=[System.Drawing.SystemIcons]::Information; $n.Visible=$true; $n.ShowBalloonTip(4000,$t,$m,'Info'); Start-Sleep -Milliseconds 300; $n.Dispose() }; "
	var scrub := "Remove-Item Env:RDHX_API_KEY,Env:RDHX_SANITIZED_API_KEY,Env:SANITATOR_API_KEY,Env:SANITATOR_HMAC_SECRET,Env:TELEGRAM_BOT_TOKEN,Env:TELEGRAM_CHAT_ID,Env:DISCORD_BOT_TOKEN,Env:DISCORD_USER_ID,Env:DISCORD_VOICE_CHANNEL_ID,Env:SANITATOR_URL -ErrorAction SilentlyContinue; "
	return scrub + (ns_shim if ps_cmd.contains("notify-send") else "") + ps_cmd

static func _linux_bwrap_prefix() -> PackedStringArray:
	var args := PackedStringArray()
	if FileAccess.file_exists("/usr/bin/bwrap"):
		args.append_array(PackedStringArray(["/usr/bin/bwrap", "--ro-bind", "/", "/", "--dev", "/dev", "--proc", "/proc", "--tmpfs", "/tmp", "--unshare-pid", "--die-with-parent", "--new-session"]))
		var rdir := OS.get_environment("XDG_RUNTIME_DIR")
		if rdir != "" and DirAccess.dir_exists_absolute(rdir):
			args.append_array(PackedStringArray(["--bind", rdir, rdir]))
	return args

static func run(cmd: String) -> Dictionary:
	if is_dangerous(cmd):
		return {"ok": false, "code": -1, "blocked": true, "output": "Blocked dangerous command"}
	var out := []
	if OS.get_name() == "Windows":
		var ps_cmd := _to_ps_cmd(cmd)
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
	var args := PackedStringArray(["-k", "3s", limit]) + _linux_bwrap_prefix()
	args.append_array(PackedStringArray(["bash", "-c", "printf %s " + b64 + " | base64 -d | bash"]))
	var code := OS.execute("timeout", args, out, true)
	var text := ("".join(out)).strip_edges()
	if code == 124:
		text = "Command timed out (%s)" % limit
	elif text.length() > 2400:
		text = text.substr(0, 2400) + "..."
	return {"ok": code == 0, "code": code, "blocked": false, "output": text}

static func run_async(cmd: String) -> bool:
	if is_dangerous(cmd):
		return false
	if OS.get_name() == "Windows":
		OS.create_process("powershell", PackedStringArray(["-NoProfile", "-WindowStyle", "Hidden", "-Command", _to_ps_cmd(cmd)]))
		return true
	var bwrap := _linux_bwrap_prefix()
	var shell_args := PackedStringArray(["bash", "-c", _SCRUB_ENV + _PATH_PREFIX + cmd])
	if bwrap.is_empty():
		OS.create_process(shell_args[0], shell_args.slice(1))
	else:
		OS.create_process(bwrap[0], bwrap.slice(1) + shell_args)
	return true

static func run_parallel(cmds: Array[String], on_progress: Callable, on_done: Callable) -> void:
	var valid: Array[String] = []
	for c in cmds:
		var t := c.strip_edges()
		if t != "" and not is_dangerous(t):
			valid.append(t)
	var total := valid.size()
	if total == 0:
		on_done.call([])
		return
	var state := {"done": 0, "results": [], "mutex": Mutex.new()}
	on_progress.call(0, total)
	for c in valid:
		WorkerThreadPool.add_task(func():
			var r := run(c)
			var m: Mutex = state["mutex"]
			m.lock()
			state["done"] = int(state["done"]) + 1
			state["results"].append({"cmd": c, "ok": r["ok"], "output": r["output"]})
			var cur_done := int(state["done"])
			var snap_res: Array = state["results"].duplicate()
			on_progress.call_deferred(cur_done, total)
			if cur_done == total:
				on_done.call_deferred(snap_res)
			m.unlock()
		)
