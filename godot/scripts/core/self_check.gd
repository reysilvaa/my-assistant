extends SceneTree

const LLMParser := preload("res://scripts/core/llm_parser.gd")
const ExecutorScript := preload("res://scripts/core/executor.gd")
const ChatRouter := preload("res://scripts/core/chat_router.gd")
const LLMClientScript := preload("res://scripts/core/llm.gd")
const AvatarScript := preload("res://scripts/avatar/avatar.gd")
const VoiceScript := preload("res://scripts/audio/voice.gd")

func _init() -> void:
	# 1. LLMParser: order-independent tags + CMD
	var r1 := LLMParser.parse_reply("Halo! | やあ！ | MEM: suka kopi | MOOD: tease | FEEL: santai | LEARN: jangan spam | CMD: echo ok")
	assert(r1["display"] == "Halo!", "display mismatch: " + r1["display"])
	assert(r1["tts"] == "やあ！", "tts mismatch: " + r1["tts"])
	assert(r1["mood"] == "tease", "mood mismatch: " + r1["mood"])
	assert(r1["fact"] == "suka kopi", "fact mismatch: " + r1["fact"])
	assert(r1["feel"] == "santai", "feel mismatch: " + r1["feel"])
	assert(r1["learn"] == "jangan spam", "learn mismatch: " + r1["learn"])
	assert(r1["cmd"] == "echo ok", "cmd mismatch: " + r1["cmd"])

	# 2. LLMParser: reversed tag order
	var r2 := LLMParser.parse_reply("Siap! | 了解！ | MOOD: angry | MEM: dev linux")
	assert(r2["mood"] == "angry" and r2["fact"] == "dev linux", "reversed tags failed")

	# 3. Executor: denylist safety + benign path false-positive check
	assert(ExecutorScript.is_dangerous("rm -rf /tmp/x"), "must block rm -rf")
	assert(ExecutorScript.is_dangerous("sudo ls"), "must block sudo")
	assert(ExecutorScript.is_dangerous("source /tmp/evil.sh"), "must block leading source")
	assert(not ExecutorScript.is_dangerous("ls -la /tmp/source_dir"), "must allow path containing 'source'")
	assert(not ExecutorScript.is_dangerous("echo hello 'world'"), "must allow benign echo")

	# 4. Executor.run direct argv execution
	var res := ExecutorScript.run("printf 'ok-123'")
	assert(res["ok"] and res["output"] == "ok-123", "Executor.run failed: " + str(res))

	# 5. Compile check on refactored scripts
	assert(ChatRouter != null and LLMClientScript != null and AvatarScript != null and VoiceScript != null)

	print("SELF_CHECK_OK")
	quit(0)
