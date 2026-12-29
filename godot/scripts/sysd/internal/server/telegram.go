package server

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"time"
)

func runFile(name string) string {
	if runtime.GOOS == "windows" {
		return filepath.Join(os.TempDir(), name)
	}
	d := os.Getenv("XDG_RUNTIME_DIR")
	if d == "" {
		d = "/tmp"
	}
	return filepath.Join(d, name)
}

type tgUpdatesResp struct {
	OK     bool `json:"ok"`
	Result []struct {
		UpdateID int64 `json:"update_id"`
		Message  *struct {
			Chat struct {
				ID int64 `json:"id"`
			} `json:"chat"`
			Text    string `json:"text"`
			Caption string `json:"caption"`
			Voice   *struct {
				FileID string `json:"file_id"`
			} `json:"voice"`
			Photo []struct {
				FileID string `json:"file_id"`
			} `json:"photo"`
		} `json:"message"`
	} `json:"result"`
}

func startTelegramBridge() {
	token := strings.TrimSpace(os.Getenv("TELEGRAM_BOT_TOKEN"))
	allowedStr := strings.TrimSpace(os.Getenv("TELEGRAM_CHAT_ID"))
	if token == "" || allowedStr == "" {
		return
	}
	allowedID, err := strconv.ParseInt(allowedStr, 10, 64)
	if err != nil {
		return
	}
	base := "https://api.telegram.org/bot" + token
	pollClient := &http.Client{Timeout: 35 * time.Second}
	sendClient := &http.Client{Timeout: 15 * time.Second}
	var offset int64
	if resp, err := sendClient.Get(base + "/getUpdates?timeout=0&offset=-1"); err == nil {
		var initU tgUpdatesResp
		if json.NewDecoder(resp.Body).Decode(&initU) == nil && initU.OK && len(initU.Result) > 0 {
			offset = initU.Result[len(initU.Result)-1].UpdateID + 1
		}
		resp.Body.Close()
	}

	for {
		resp, err := pollClient.Get(fmt.Sprintf("%s/getUpdates?timeout=25&offset=%d", base, offset))
		if err != nil {
			time.Sleep(5 * time.Second)
			continue
		}
		var u tgUpdatesResp
		_ = json.NewDecoder(resp.Body).Decode(&u)
		resp.Body.Close()
		if !u.OK {
			time.Sleep(5 * time.Second)
			continue
		}
		for _, item := range u.Result {
			offset = item.UpdateID + 1
			if item.Message == nil || item.Message.Chat.ID != allowedID {
				continue
			}
			txt := strings.TrimSpace(item.Message.Text)
			if item.Message.Voice != nil && item.Message.Voice.FileID != "" {
				tr := transcribeTelegramVoice(sendClient, token, item.Message.Voice.FileID)
				if tr == "" {
					tgSendText(sendClient, base, allowedStr, "Suara VN-nya kurang jelas nih, coba kirim lagi ya!")
					continue
				}
				reply := askChelseaViaFile(tr)
				tgSendText(sendClient, base, allowedStr, reply)
				continue
			}
			if len(item.Message.Photo) > 0 {
				fid := item.Message.Photo[len(item.Message.Photo)-1].FileID
				dst := runFile("waifu_tg_photo.jpg")
				if err := tgDownloadFile(sendClient, token, fid, dst); err != nil {
					tgSendText(sendClient, base, allowedStr, "Gagal unduh foto dari Telegram.")
					continue
				}
				capTxt := strings.TrimSpace(item.Message.Caption)
				if capTxt == "" {
					capTxt = "lihat foto ini dong"
				}
				reply := askChelseaViaFile("[IMG:" + dst + "] " + capTxt)
				tgSendText(sendClient, base, allowedStr, reply)
				continue
			}
			if txt == "" {
				continue
			}
			if txt == "/ss" || txt == "/screen" {
				if _, code := SendTelegramScreen("Layar laptop Chelsea sekarang!"); code != 0 {
					tgSendText(sendClient, base, allowedStr, "Gagal ambil screenshot.")
				}
				continue
			}
			if txt == "/selfie" {
				reply := askChelseaViaFile("kirim selfie dong!")
				tgSendText(sendClient, base, allowedStr, reply)
				continue
			}
			reply := askChelseaViaFile(txt)
			tgSendText(sendClient, base, allowedStr, reply)
		}
	}
}

func tgDownloadFile(c *http.Client, token, fileID, dstPath string) error {
	resp, err := c.Get("https://api.telegram.org/bot" + token + "/getFile?file_id=" + url.QueryEscape(fileID))
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	var meta struct {
		OK     bool `json:"ok"`
		Result struct {
			FilePath string `json:"file_path"`
		} `json:"result"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&meta); err != nil || !meta.OK || meta.Result.FilePath == "" {
		return fmt.Errorf("getFile failed")
	}
	dl, err := c.Get("https://api.telegram.org/file/bot" + token + "/" + meta.Result.FilePath)
	if err != nil {
		return err
	}
	defer dl.Body.Close()
	f, err := os.Create(dstPath)
	if err != nil {
		return err
	}
	defer f.Close()
	_, err = io.Copy(f, io.LimitReader(dl.Body, 20<<20))
	return err
}

func transcribeTelegramVoice(c *http.Client, token, fileID string) string {
	ogg := runFile("waifu_tg_in.ogg")
	wav := runFile("waifu_tg_in.wav")
	defer os.Remove(ogg)
	defer os.Remove(wav)
	if err := tgDownloadFile(c, token, fileID, ogg); err != nil {
		return ""
	}
	if err := exec.Command("ffmpeg", "-y", "-i", ogg, "-ar", "16000", "-ac", "1", "-f", "wav", wav).Run(); err != nil {
		return ""
	}
	home, _ := os.UserHomeDir()
	var out []byte
	var err error
	if runtime.GOOS == "windows" {
		whisperBin := filepath.Join(home, ".local", "bin", "whisper-cli.exe")
		modelPath := filepath.Join(home, ".local", "share", "whisper.cpp", "models", "ggml-base.bin")
		if _, stErr := os.Stat(whisperBin); stErr == nil {
			out, err = exec.Command(whisperBin, "-m", modelPath, "-l", "id", "-t", "4", "-bo", "1", "-bs", "1", "-np", "--prompt", "Bahasa Indonesia santai", "-nt", "-f", wav).Output()
		} else {
			py := filepath.Join(home, ".local", "share", "pipx", "venvs", "piper-tts", "Scripts", "python.exe")
			if _, pyErr := os.Stat(py); pyErr != nil {
				py = "python"
			}
			exePath, _ := os.Executable()
			sttScript := filepath.Join(filepath.Dir(exePath), "..", "audio", "win_stt.py")
			out, err = exec.Command(py, sttScript, wav).Output()
		}
	} else {
		out, err = exec.Command(
			home+"/.local/bin/whisper-cli",
			"-m", home+"/.local/share/whisper.cpp/models/ggml-base.bin",
			"-l", "id", "-t", "4", "-bo", "1", "-bs", "1", "-np",
			"--prompt", "Bahasa Indonesia santai", "-nt", "-f", wav,
		).Output()
	}
	if err != nil {
		return ""
	}
	tr := strings.TrimSpace(string(out))
	if tr == "" || strings.Contains(tr, "[BLANK_AUDIO]") {
		return ""
	}
	return tr
}

func askChelseaViaFile(prompt string) string {
	inFile, outFile := runFile("waifu_tg_in.txt"), runFile("waifu_tg_out.txt")
	_ = os.Remove(outFile)
	reqID := strconv.FormatInt(time.Now().UnixNano(), 10)
	payload, _ := json.Marshal(map[string]string{"id": reqID, "prompt": prompt})
	tmpIn := inFile + ".tmp"
	if err := os.WriteFile(tmpIn, payload, 0600); err != nil {
		return "Gagal kirim ke Chelsea."
	}
	if err := os.Rename(tmpIn, inFile); err != nil {
		_ = os.Remove(tmpIn)
		return "Gagal kirim ke Chelsea."
	}
	deadline := time.Now().Add(120 * time.Second)
	for time.Now().Before(deadline) {
		if b, err := os.ReadFile(outFile); err == nil {
			_ = os.Remove(outFile)
			raw := strings.TrimSpace(string(b))
			if raw == "" {
				continue
			}
			var res struct {
				ID      string `json:"id"`
				Display string `json:"display"`
			}
			if json.Unmarshal([]byte(raw), &res) == nil {
				if res.ID != reqID {
					continue
				}
				if d := strings.TrimSpace(res.Display); d != "" {
					return d
				}
				continue
			}
			return raw
		}
		time.Sleep(300 * time.Millisecond)
	}
	return "Chelsea lagi sibuk/timeout."
}
