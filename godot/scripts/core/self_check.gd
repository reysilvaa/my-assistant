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
	_check(not LLMClientScript._is_safe_autonomous_cmd("rm -f memory.json # browse.sh "), "must block comment bypass")
	_check(LLMClientScript._is_safe_autonomous_cmd("/tmp/browse.sh youtube lofi"), "must allow browse.sh")
	_check(not LLMClientScript._is_safe_autonomous_cmd("/tmp/observe.sh --sleep"), "must block autonomous sleep")
	_check(not LLMParser.promised_cmd("suara kamu lucu banget"), "false-positive promised_cmd")
	_check(LLMParser.promised_cmd("puterin lagu lofi"), "must match promised_cmd")
	var llm_test := LLMClientScript.new()
	llm_test.providers = [{"model": "flash", "fast": true}, {"model": "pro", "fast": false}]
	_check(llm_test._pick_start_idx("high") == 1 and llm_test._pick_start_idx("none") == 0, "effort routing failed")

	# 6. IPC correlation payload parsing
	var r_ipc := ChatRouter.new()
	var p_json := r_ipc._parse_ipc_payload('{"id":"req-99","prompt":"  halo  "}')
	_check(p_json[0] == "req-99" and p_json[1] == "halo", "IPC json parse failed: " + str(p_json))
	var p_plain := r_ipc._parse_ipc_payload("plain text")
	_check(p_plain[0] == "" and p_plain[1] == "plain text", "IPC plain parse failed: " + str(p_plain))
	var p_null := r_ipc._parse_ipc_payload('{"id":null,"prompt":null}')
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

	# 8. Split AvatarPoses dispatch across all 4 modules
	var ps := {"hip_roll": 0.0, "hip_yaw": 0.0, "c_pitch": 0.0, "c_roll": 0.0, "h_pitch": 0.0, "h_yaw_off": 0.0, "h_tilt": 0.0, "la": [0, 0, 0, 0, 0, "relaxed"], "ra": [0, 0, 0, 0, 0, "relaxed"], "legs": [0, 0, 0, 0, 0, 0], "sfx_stage": 0, "sfx": ""}
	for pname in ["stretch", "sleepy_nod", "sit_swing", "think", "salute", "point_up", "arms_cross", "bow_sorry", "dance", "selfie_peace"]:
		AvatarScript.AvatarPoses.apply_pose(pname, 1.0, 0.5, 2.0, ps)
	_check(AvatarScript.AvatarPoses.HAND_SHAPES.has("point"), "missing point hand shape")

	# 9. Compile check on refactored scripts
	_check(ChatRouter != null and LLMClientScript != null and AvatarScript != null and VoiceScript != null and SysMonScript != null and MainScript != null, "preload failed")

	print("SELF_CHECK_OK")
	quit(0)
