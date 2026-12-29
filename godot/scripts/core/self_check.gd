extends SceneTree

const LLMParser := preload("res://scripts/core/llm_parser.gd")
const ExecutorScript := preload("res://scripts/core/executor.gd")
const ChatRouter := preload("res://scripts/core/chat_router.gd")
const LLMClientScript := preload("res://scripts/core/llm.gd")
const AvatarScript := preload("res://scripts/avatar/avatar.gd")
const VoiceScript := preload("res://scripts/audio/voice.gd")
const SysMonScript := preload("res://scripts/system/system_monitor.gd")
const MainScript := preload("res://Main.gd")

func _check(cond: bool, msg: String) -> void:
	if not cond:
		push_error("FAIL: " + msg)
		quit(1)

func _init() -> void:
	# 1. LLMParser: order-independent tags + CMD
	var r1 := LLMParser.parse_reply("Halo! | やあ！ | MEM: suka kopi | MOOD: tease | FEEL: santai | LEARN: jangan spam | CMD: echo ok")
	_check(r1["display"] == "Halo!", "display mismatch: " + r1["display"])
	_check(r1["tts"] == "やあ！", "tts mismatch: " + r1["tts"])
	_check(r1["mood"] == "tease", "mood mismatch: " + r1["mood"])
	_check(r1["fact"] == "suka kopi", "fact mismatch: " + r1["fact"])
	_check(r1["feel"] == "santai", "feel mismatch: " + r1["feel"])
	_check(r1["learn"] == "jangan spam", "learn mismatch: " + r1["learn"])
	_check(r1["cmd"] == "echo ok", "cmd mismatch: " + r1["cmd"])

	# 2. LLMParser: reversed & leading tag order
	var r2 := LLMParser.parse_reply("Siap! | 了解！ | MOOD: angry | MEM: dev linux")
	_check(r2["mood"] == "angry" and r2["fact"] == "dev linux", "reversed tags failed")
	var r3 := LLMParser.parse_reply("MOOD: tease | Halo! | やあ！")
	_check(r3["mood"] == "tease" and r3["display"] == "Halo!" and r3["tts"] == "やあ！", "leading tag failed: " + str(r3))

	# 3. Executor: denylist safety + benign path false-positive
	_check(ExecutorScript.is_dangerous("rm -rf /tmp/x"), "must block rm -rf")
	_check(ExecutorScript.is_dangerous("sudo ls"), "must block sudo")
	_check(ExecutorScript.is_dangerous("source /tmp/evil.sh"), "must block leading source")
	_check(ExecutorScript.is_dangerous("cat .env"), "must block .env")
	_check(not ExecutorScript.is_dangerous("cat .env.example"), "must allow .env.example")
	_check(not ExecutorScript.is_dangerous("ls -la /tmp/source_dir"), "must allow path containing 'source'")
	_check(not ExecutorScript.is_dangerous("echo hello 'world'"), "must allow benign echo")

	# 4. Executor.run safe execution + secret env scrubbing
	var res := ExecutorScript.run("printf 'ok-123:%s' \"$RDHX_API_KEY\"")
	_check(res["ok"] and res["output"] == "ok-123:", "Executor.run failed or leaked key: " + str(res))

	# 5. Autonomous CMD safety
	_check(LLMClientScript._is_safe_autonomous_cmd("git status"), "must allow git status")
	_check(not LLMClientScript._is_safe_autonomous_cmd("git reset --hard HEAD"), "must block git reset")
	_check(not LLMClientScript._is_safe_autonomous_cmd("rm -f memory.json # mcp:media: "), "must block comment bypass")
	_check(LLMClientScript._is_safe_autonomous_cmd("mcp:media:{\"action\":\"youtube\",\"arg\":\"lofi\"}"), "must allow shorthand autonomous media MCP")
	_check(LLMClientScript._is_safe_autonomous_cmd("mcp:media:media:{\"action\":\"youtube\",\"arg\":\"lofi\"}"), "must allow full autonomous media MCP")
	_check(not LLMClientScript._is_safe_autonomous_cmd("mcp:apps:{\"flag\":\"--sleep\"}"), "must block shorthand autonomous sleep")
	_check(not LLMClientScript._is_safe_autonomous_cmd("mcp:apps:apps:{\"flag\":\"--sleep\"}"), "must block full autonomous sleep")
	_check(not LLMParser.promised_cmd("suara kamu lucu banget"), "false-positive promised_cmd")
	_check(LLMParser.promised_cmd("puterin lagu lofi"), "must match promised_cmd")
	var llm_test := LLMClientScript.new()
	llm_test.providers = [{"model": "flash", "fast": true}, {"model": "pro", "fast": false}]
	_check(llm_test._pick_start_idx("high") == 1 and llm_test._pick_start_idx("none") == 0, "effort routing failed")

	# 6. IPC correlation payload parsing
	var r_ipc := ChatRouter.new()
	var p_json: Array = r_ipc.remote._parse_ipc_payload('{"id":"req-99","prompt":"  halo  "}')
	_check(p_json[0] == "req-99" and p_json[1] == "halo", "IPC json parse failed: " + str(p_json))
	var p_plain: Array = r_ipc.remote._parse_ipc_payload("plain text")
	_check(p_plain[0] == "" and p_plain[1] == "plain text", "IPC plain parse failed: " + str(p_plain))
	var p_null: Array = r_ipc.remote._parse_ipc_payload('{"id":null,"prompt":null}')
	_check(p_null[0] == "" and p_null[1] == "", "IPC null parse failed: " + str(p_null))

	# 7. MemoryStore key=value upsert & delete
	var mem := MemoryStore.new()
	mem.add_fact("panggilan=sayang")
	mem.add_fact("Panggilan = Kakak")
	_check(mem.facts.size() == 1 and mem.facts[0] == "panggilan=Kakak", "kv upsert failed: " + str(mem.facts))
	mem.add_fact("panggilan=")
	_check(mem.facts.is_empty(), "kv delete failed: " + str(mem.facts))
	mem.add_fact("user baru putus sama ceweknya")
	mem.add_fact("user baru putus dan diselingkuhin sama ceweknya")
	_check(mem.facts.size() == 1, "fuzzy dedup failed: " + str(mem.facts))

	# 8. Composable Pose DSL + anatomical clamps + aliases
	var ps := {"hip_roll": 0.0, "hip_yaw": 0.0, "hip_pitch": 0.0, "c_pitch": 0.0, "c_roll": 0.0, "sh_l": 0.0, "sh_r": 0.0, "h_pitch": 0.0, "h_yaw_off": 0.0, "h_tilt": 0.0, "la": [0.0, 0.0, 0.0, 0.0, 0.0, "relaxed"], "ra": [0.0, 0.0, 0.0, 0.0, 0.0, "relaxed"], "legs": [0.0, 0.0, 0.0, 0.0, 0.0, 0.0], "rx": 0.0, "ry": 0.0, "rz": 0.0, "ryaw": 0.0, "eyes": {}, "mouth": {}, "brows": {}, "sfx_stage": 0, "sfx": ""}
	AvatarScript.AvatarPoses.apply_pose("body=float,legs=hover,la=hip,ra=wave,hr=peace,head=tilt_r,la_up=-99,z=99", 1.0, 0.5, 2.0, ps)
	_check(absf(ps["la"][0] - (-0.65)) < 0.01 and absf(ps["rz"] - 0.75) < 0.01 and ps["ra"][5] == "peace", "DSL compose/clamp failed: " + str(ps))
	AvatarScript.AvatarPoses.apply_pose("arms=hand_mouth,head=shy>la=hip,ra=point,hr=thumbs_up,mir=1", 1.0, 1.5, 2.0, ps)
	_check(ps["la"][5] == "thumbs_up", "DSL stage+mirror failed: " + str(ps["la"]))
	AvatarScript.AvatarPoses.apply_pose("hips=twist_l,shoulders=shrug,lknee=deep,rknee=soft,wrists=up,palm=front,ankles=out,toes=out,mouth=cat,eyes=wink_l,brows=worried", 1.0, 0.5, 2.0, ps)
	_check(ps["legs"].size() == 14 and ps["la"].size() == 8 and ps["la"][6] > 0.3 and ps["legs"][2] > 1.5 and ps["sh_l"] > 0.2 and ps["mouth"].get("mouth") == "cat", "wrist/ankle/face DSL failed: " + str(ps))
	AvatarScript.AvatarPoses.apply_pose("legs=squat", 1.0, 0.5, 2.0, ps)
	_check(ps["legs"][4] < -0.5 and ps["ry"] < -0.05, "flat-sole squat planting failed: " + str(ps["legs"]) + " ry=" + str(ps["ry"]))
	var fc := AvatarScript.AvatarPoses.Fingers.resolve("09095")
	_check(fc.size() == 5 and fc[0] == 0.0 and fc[1] > 0.9, "custom finger code failed: " + str(fc))

	_check(LLMClientScript._is_safe_autonomous_cmd("pose:body=dance>body=excited"), "must allow multi-stage pose")
	var av_test := AvatarScript.new()
	for vb in ["hype", "rock", "sad", "chill", "upbeat"]:
		av_test.set_music_playing(true, vb)
		_check(av_test.action_name.contains("="), "music vibe pose missing for " + vb)
	av_test.trigger_pose("body=dance>body=excited", 2.0, true)
	av_test.action_t = 2.5
	av_test.update(0.1, null, false)
	_check(av_test.pose_loop and av_test.action_name == "body=dance>body=excited", "pose_loop must keep looping")
	_check(ChatRouter != null and LLMClientScript != null and AvatarScript != null and VoiceScript != null and SysMonScript != null and MainScript != null, "preload failed")

	assert(LLMParser.parse_reply("Oke! | はい！ | MOOD: happy | CMD: mcp:notes:{\"action\":\"save\",\"text\":\"hi\"} | CMD: mcp:clipboard:{\"action\":\"get\"}")["cmd"] == "mcp:notes:{\"action\":\"save\",\"text\":\"hi\"}", "multi CMD should keep only first")
	assert(LLMParser.promised_cmd("tes mcp"), "promised_cmd should match 'tes mcp'")
	assert(LLMParser.promised_cmd("Aku tes semua MCP sekarang ya"), "promised_cmd should match 'tes semua'")
	assert(LLMParser.promised_cmd("play lofi"), "promised_cmd should match 'play lofi'")
	print("SELF_CHECK_OK")
	quit(0)
