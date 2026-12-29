import { Client, GatewayIntentBits } from "discord.js";
import {
  joinVoiceChannel,
  createAudioPlayer,
  createAudioResource,
  AudioPlayerStatus,
  EndBehaviorType,
  VoiceConnectionStatus,
  entersState,
} from "@discordjs/voice";
import prism from "prism-media";
import { execFile } from "node:child_process";
import { promisify } from "node:util";
import fs from "node:fs";
import os from "node:os";

const execFileAsync = promisify(execFile);
const TOKEN = (process.env.DISCORD_BOT_TOKEN || "").trim();
const ALLOWED_USER = (process.env.DISCORD_USER_ID || "").trim();
const TARGET_VC = (process.env.DISCORD_VOICE_CHANNEL_ID || "").trim();
if (!TOKEN || !ALLOWED_USER) process.exit(0);

const RUN_DIR = process.env.XDG_RUNTIME_DIR || process.env.TEMP || "/tmp";
const DC_IN = `${RUN_DIR}/waifu_dc_in.txt`;
const DC_OUT = `${RUN_DIR}/waifu_dc_out.json`;
const HOME = os.homedir();
const WHISPER_BIN = process.platform === "win32" ? `${HOME}/.local/bin/whisper-cli.exe` : `${HOME}/.local/bin/whisper-cli`;
const WHISPER_MODEL = `${HOME}/.local/share/whisper.cpp/models/ggml-base.bin`;
const TTS_URL = "http://127.0.0.1:5055/tts";

const client = new Client({
  intents: [GatewayIntentBits.Guilds, GatewayIntentBits.GuildVoiceStates],
});

let conn = null;
let activeChannel = null;
let player = createAudioPlayer();
let busy = false;
let listening = new Set();

async function askChelsea(prompt) {
  try { fs.unlinkSync(DC_OUT); } catch {}
  const reqId = `${Date.now()}-${Math.random().toString(36).slice(2, 7)}`;
  const tmpIn = `${DC_IN}.tmp`;
  fs.writeFileSync(tmpIn, JSON.stringify({ id: reqId, prompt }), "utf8");
  fs.renameSync(tmpIn, DC_IN);
  const deadline = Date.now() + 120000;
  while (Date.now() < deadline) {
    if (fs.existsSync(DC_OUT)) {
      try {
        const raw = fs.readFileSync(DC_OUT, "utf8").trim();
        try { fs.unlinkSync(DC_OUT); } catch {}
        if (raw) {
          const parsed = JSON.parse(raw);
          if (parsed && typeof parsed === "object" && !Array.isArray(parsed) && parsed.id === reqId) {
            return parsed;
          }
        }
      } catch {}
    }
    await new Promise((r) => setTimeout(r, 250));
  }
  return null;
}

async function speakInVC(ttsText, mood = "happy") {
  if (!ttsText || !conn) return;
  const headers = { "Content-Type": "text/plain" };
  const sysdTok = (process.env.SYSD_TOKEN || "").trim();
  if (sysdTok) headers.Authorization = `Bearer ${sysdTok}`;
  const res = await fetch(`${TTS_URL}?mood=${encodeURIComponent(mood)}`, {
    method: "POST",
    headers,
    body: ttsText,
  });
  if (!res.ok) return;
  const wavPath = (await res.text()).trim();
  if (!wavPath || !fs.existsSync(wavPath)) return;
  player.play(createAudioResource(wavPath));
  await new Promise((resolve) => {
    const done = () => {
      clearTimeout(timer);
      player.off(AudioPlayerStatus.Idle, done);
      resolve();
    };
    const timer = setTimeout(done, 60000);
    player.once(AudioPlayerStatus.Idle, done);
  });
}

async function sendSubtitle(display, tts) {
  if (!activeChannel || !display) return;
  try {
    const line = tts ? `**Chelsea:** ${display}\n-# ${tts}` : `**Chelsea:** ${display}`;
    await activeChannel.send(line);
  } catch (e) {
    console.error("[discord-voice] subtitle send failed:", e.message);
  }
}

function pcmRms(buf) {
  let sum = 0;
  const n = Math.floor(buf.length / 2);
  for (let i = 0; i < n; i += 4) {
    const s = buf.readInt16LE(i * 2);
    sum += s * s;
  }
  return Math.sqrt(sum / Math.max(1, n / 4));
}

async function handleSpeech(pcmBuf) {
  if (pcmBuf.length < 48000 || pcmRms(pcmBuf) < 350) return; // <0.25s or silence
  busy = true;
  const pcmPath = `${RUN_DIR}/waifu_dc_in.pcm`;
  const wavPath = `${RUN_DIR}/waifu_dc_in.wav`;
  try {
    fs.writeFileSync(pcmPath, pcmBuf);
    await execFileAsync("ffmpeg", [
      "-y", "-f", "s16le", "-ar", "48000", "-ac", "2", "-i", pcmPath,
      "-ar", "16000", "-ac", "1", wavPath,
    ]);
    let stdout = "";
    if (process.platform === "win32" && !fs.existsSync(WHISPER_BIN)) {
      const pipxPy = `${HOME}/.local/share/pipx/venvs/piper-tts/Scripts/python.exe`;
      const py = fs.existsSync(pipxPy) ? pipxPy : "python";
      ({ stdout } = await execFileAsync(py, [new URL("../godot/scripts/audio/win_stt.py", import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, "$1"), wavPath]));
    } else {
      ({ stdout } = await execFileAsync(WHISPER_BIN, [
        "-m", WHISPER_MODEL, "-l", "id", "-t", "4", "-bo", "1", "-bs", "1",
        "-np", "--prompt", "Bahasa Indonesia santai", "-nt", "-f", wavPath,
      ]));
    }
    const txt = stdout.trim();
    if (!txt || txt.includes("[BLANK_AUDIO]") || txt.length < 3 || /^(Bahasa\s+)?Indonesia,?\s*日本語$/i.test(txt)) return;
    const reply = await askChelsea(txt);
    if (reply?.display) await sendSubtitle(reply.display, reply.tts);
    if (reply?.tts) await speakInVC(reply.tts, reply.mood || "happy");
    if (reply?.leave && conn) {
      try { conn.destroy(); } catch {}
      conn = null;
      activeChannel = null;
    }
  } catch (err) {
    console.error("[discord-voice]", err.message);
  } finally {
    try { fs.unlinkSync(pcmPath); } catch {}
    try { fs.unlinkSync(wavPath); } catch {}
    busy = false;
  }
}

function attachReceiver(connection) {
  connection.subscribe(player);
  connection.receiver.speaking.on("start", (userId) => {
    if (busy || listening.has(userId)) return;
    if (ALLOWED_USER && userId !== ALLOWED_USER) return;
    listening.add(userId);
    const opusStream = connection.receiver.subscribe(userId, {
      end: { behavior: EndBehaviorType.AfterSilence, duration: 900 },
    });
    const decoder = new prism.opus.Decoder({ rate: 48000, channels: 2, frameSize: 960 });
    const chunks = [];
    opusStream.pipe(decoder);
    decoder.on("data", (c) => chunks.push(c));
    const finish = () => {
      listening.delete(userId);
      if (!busy && chunks.length > 0) handleSpeech(Buffer.concat(chunks));
    };
    decoder.once("end", finish);
    decoder.once("error", () => listening.delete(userId));
    opusStream.once("error", () => listening.delete(userId));
  });
}

async function joinAndGreet(guild, channelId) {
  if (conn) {
    try { conn.destroy(); } catch {}
    conn = null;
  }
  activeChannel = guild.channels.cache.get(channelId) || null;
  conn = joinVoiceChannel({
    channelId,
    guildId: guild.id,
    adapterCreator: guild.voiceAdapterCreator,
    selfDeaf: false,
    selfMute: false,
  });
  try {
    await entersState(conn, VoiceConnectionStatus.Ready, 15000);
    attachReceiver(conn);
    await sendSubtitle("Ehehe! Halo, aku udah masuk nih!", "えへへ！もしもし、オイラきたぞ！");
    await speakInVC("えへへ！もしもし、オイラきたぞ！", "happy");
  } catch (e) {
    console.error("[discord-voice] join failed:", e.message);
    try { conn.destroy(); } catch {}
    conn = null;
    activeChannel = null;
  }
}

client.on("voiceStateUpdate", async (oldState, newState) => {
  if (newState.member?.user?.bot) return;
  if (ALLOWED_USER && newState.id !== ALLOWED_USER) return;

  if (newState.channelId && newState.channelId !== oldState.channelId) {
    if (TARGET_VC && newState.channelId !== TARGET_VC) return;
    await joinAndGreet(newState.guild, newState.channelId);
  } else if (!newState.channelId && conn && oldState.channelId === conn.joinConfig.channelId) {
    try { conn.destroy(); } catch {}
    conn = null;
    activeChannel = null;
  }
});

client.once("clientReady", async () => {
  console.log(`[discord-voice] ready as ${client.user.tag}`);
  for (const guild of client.guilds.cache.values()) {
    const vs = ALLOWED_USER
      ? guild.voiceStates.cache.get(ALLOWED_USER)
      : guild.voiceStates.cache.find((s) => s.channelId && (!TARGET_VC || s.channelId === TARGET_VC) && !s.member?.user?.bot);
    if (vs?.channelId && (!TARGET_VC || vs.channelId === TARGET_VC)) {
      await joinAndGreet(guild, vs.channelId);
      break;
    }
  }
});
client.on("error", (err) => console.error("[discord-voice] client error:", err.message));
process.on("unhandledRejection", (err) => console.error("[discord-voice] unhandled rejection:", err));
client.login(TOKEN);
