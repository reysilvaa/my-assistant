package server

import (
	"bytes"
	"fmt"
	"io"
	"mime/multipart"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"

	"sysd/internal/desktop"
)

func tgConfig() (string, string, bool) {
	token := strings.TrimSpace(os.Getenv("TELEGRAM_BOT_TOKEN"))
	chatID := strings.TrimSpace(os.Getenv("TELEGRAM_CHAT_ID"))
	if token == "" || chatID == "" {
		return "", "", false
	}
	return "https://api.telegram.org/bot" + token, chatID, true
}

func SendTelegramText(text string) (string, int) {
	base, chatID, ok := tgConfig()
	if !ok {
		return "Telegram not configured", 1
	}
	tgSendText(&http.Client{Timeout: 12 * time.Second}, base, chatID, strings.TrimSpace(text))
	return "Sent to Telegram", 0
}

func SendTelegramScreen(caption string) (string, int) {
	base, chatID, ok := tgConfig()
	if !ok {
		return "Telegram not configured", 1
	}
	shot := runFile("waifu_tg_ss.png")
	if p, code := desktop.Screenshot(shot); code == 0 && p != "" {
		tgSendFile(&http.Client{Timeout: 18 * time.Second}, base, chatID, "sendPhoto", "photo", "screen.png", p, caption)
		return "Screenshot sent to Telegram", 0
	}
	return "Failed to capture screenshot", 1
}

func SendTelegramSelfie(caption string) (string, int) {
	base, chatID, ok := tgConfig()
	if !ok {
		return "Telegram not configured", 1
	}
	out := runFile("waifu_tg_selfie.png")
	// Use fresh transparent-composited render from Godot if available (<5s old)
	if info, err := os.Stat(out); err == nil && info.Size() > 0 && time.Since(info.ModTime()) < 5*time.Second {
		tgSendFile(&http.Client{Timeout: 18 * time.Second}, base, chatID, "sendPhoto", "photo", "selfie.png", out, caption)
		return "Selfie sent to Telegram", 0
	}
	_ = os.Remove(out)
	if widB, err := exec.Command("xdotool", "search", "--name", "Desktop Waifu").Output(); err == nil {
		lines := strings.Fields(string(widB))
		if len(lines) > 0 {
			if geoB, err := exec.Command("xdotool", "getwindowgeometry", "--shell", lines[0]).Output(); err == nil {
				g := map[string]string{}
				for _, l := range strings.Split(string(geoB), "\n") {
					if k, v, ok := strings.Cut(strings.TrimSpace(l), "="); ok {
						g[k] = v
					}
				}
				w, _ := strconv.Atoi(g["WIDTH"])
				h, _ := strconv.Atoi(g["HEIGHT"])
				x, _ := strconv.Atoi(g["X"])
				y, _ := strconv.Atoi(g["Y"])
				if w > 80 && h > 100 {
					cw := w - 44
					ch := h - 62
					crop := fmt.Sprintf("%dx%d+%d+%d", cw, ch, x, y)
					_ = exec.Command("import", "-window", "root", "-crop", crop, "+repage", out).Run()
				}
			}
		}
	}
	if info, err := os.Stat(out); err != nil || info.Size() == 0 {
		if _, code := desktop.Screenshot(out); code != 0 {
			return "Failed to capture selfie", 1
		}
	}
	tgSendFile(&http.Client{Timeout: 18 * time.Second}, base, chatID, "sendPhoto", "photo", "selfie.png", out, caption)
	return "Selfie sent to Telegram", 0
}

func SendTelegramVoice(args []string) (string, int) {
	base, chatID, ok := tgConfig()
	if !ok {
		return "Telegram not configured", 1
	}
	if len(args) == 0 {
		return "Missing voice text", 1
	}
	mood := "happy"
	text := strings.TrimSpace(strings.Join(args, " "))
	if len(args) >= 2 && len(args[0]) <= 12 && !strings.ContainsAny(args[0], " \t") {
		m := strings.ToLower(args[0])
		switch m {
		case "happy", "cute", "tease", "shy", "plead", "angry", "surprised", "sad", "scared", "sleepy", "flat", "serious", "whisper", "cynical", "relaxed":
			mood = m
			text = strings.TrimSpace(strings.Join(args[1:], " "))
		}
	}
	if text == "" {
		return "Missing voice text", 1
	}
	ttsURL := "http://127.0.0.1:5055/tts?mood=" + url.QueryEscape(mood)
	c := &http.Client{Timeout: 60 * time.Second}
	req, err := http.NewRequest(http.MethodPost, ttsURL, strings.NewReader(text))
	if err != nil {
		return "TTS request error", 1
	}
	req.Header.Set("Content-Type", "text/plain")
	if tok := os.Getenv("SYSD_TOKEN"); tok != "" {
		req.Header.Set("Authorization", "Bearer "+tok)
	}
	resp, err := c.Do(req)
	if err != nil {
		return "TTS daemon unreachable", 1
	}
	wavB, _ := io.ReadAll(io.LimitReader(resp.Body, 4096))
	resp.Body.Close()
	wavPath := strings.TrimSpace(string(wavB))
	if resp.StatusCode != 200 || wavPath == "" {
		return "TTS synthesis failed", 1
	}
	oggPath := runFile("waifu_tg_vn.ogg")
	defer os.Remove(oggPath)
	if err := exec.Command("ffmpeg", "-y", "-i", wavPath, "-c:a", "libopus", "-b:a", "32k", "-ar", "48000", "-ac", "1", oggPath).Run(); err != nil {
		return "ffmpeg opus convert failed", 1
	}
	tgSendFile(c, base, chatID, "sendVoice", "voice", "chelsea.ogg", oggPath, "")
	return "Voice note sent to Telegram", 0
}

func tgSendText(c *http.Client, base, chatID, text string) {
	_, _ = c.PostForm(base+"/sendMessage", url.Values{"chat_id": {chatID}, "text": {text}})
}

func tgSendFile(c *http.Client, base, chatID, method, field, fileName, filePath, caption string) {
	f, err := os.Open(filePath)
	if err != nil {
		return
	}
	defer f.Close()
	var buf bytes.Buffer
	mw := multipart.NewWriter(&buf)
	_ = mw.WriteField("chat_id", chatID)
	if strings.TrimSpace(caption) != "" {
		_ = mw.WriteField("caption", strings.TrimSpace(caption))
	}
	pw, err := mw.CreateFormFile(field, fileName)
	if err != nil {
		return
	}
	_, _ = io.Copy(pw, f)
	_ = mw.Close()
	req, err := http.NewRequest("POST", base+"/"+method, &buf)
	if err != nil {
		return
	}
	req.Header.Set("Content-Type", mw.FormDataContentType())
	resp, err := c.Do(req)
	if err == nil {
		resp.Body.Close()
	}
}
