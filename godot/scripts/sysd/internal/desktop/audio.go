//go:build !windows

package desktop

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
)

func duckStatePath() string {
	if d := os.Getenv("XDG_RUNTIME_DIR"); d != "" {
		return d + "/waifu_duck_vols.json"
	}
	return os.TempDir() + "/waifu_duck_vols.json"
}

var (
	duckMu    sync.Mutex
	duckTimer *time.Timer
	rxStream  = regexp.MustCompile(`^\s*(\d+)\.\s+(.+?)\s*$`)
)

func loadSavedVols() map[string]string {
	m := map[string]string{}
	b, err := os.ReadFile(duckStatePath())
	if err == nil {
		_ = json.Unmarshal(b, &m)
	}
	return m
}

func saveVols(m map[string]string) {
	p := duckStatePath()
	if len(m) == 0 {
		_ = os.Remove(p)
		return
	}
	if b, err := json.Marshal(m); err == nil {
		tmp := p + ".tmp"
		if os.WriteFile(tmp, b, 0600) == nil {
			_ = os.Rename(tmp, p)
		}
	}
}

func DuckAudio() (string, int) {
	duckMu.Lock()
	defer duckMu.Unlock()

	saved := loadSavedVols()
	for _, st := range listOtherAudioStreams() {
		if _, exists := saved[st.id]; !exists {
			if vol, ok := getStreamVolume(st.id); ok {
				if v, err := strconv.ParseFloat(vol, 64); err == nil && v > 0.40 {
					saved[st.id] = vol
				}
			}
		}
		if origStr, ok := saved[st.id]; ok {
			if orig, err := strconv.ParseFloat(origStr, 64); err == nil && orig > 0.40 {
				target := orig * 0.72
				if target < 0.55 {
					target = 0.55
				}
				_ = exec.Command("wpctl", "set-volume", st.id, fmt.Sprintf("%.2f", target)).Run()
			}
		}
	}
	saveVols(saved)
	if duckTimer != nil {
		duckTimer.Stop()
	}
	duckTimer = time.AfterFunc(25*time.Second, func() {
		UnduckAudio()
	})
	return "ducked", 0
}

func UnduckAudio() (string, int) {
	duckMu.Lock()
	defer duckMu.Unlock()

	if duckTimer != nil {
		duckTimer.Stop()
		duckTimer = nil
	}
	saved := loadSavedVols()
	remaining := map[string]string{}
	for id, orig := range saved {
		if err := exec.Command("wpctl", "set-volume", id, orig).Run(); err != nil {
			if _, exists := getStreamVolume(id); exists {
				remaining[id] = orig
			}
		}
	}
	saveVols(remaining)
	return "unducked", 0
}

type audioStream struct {
	id   string
	name string
}

func listOtherAudioStreams() []audioStream {
	out, err := exec.Command("wpctl", "status").Output()
	if err != nil {
		return nil
	}
	var streams []audioStream
	inStreams := false
	for _, line := range strings.Split(string(out), "\n") {
		if strings.Contains(line, "Streams:") {
			inStreams = true
			continue
		}
		trimmed := strings.TrimSpace(line)
		if inStreams && (strings.HasPrefix(trimmed, "Video") || strings.HasPrefix(trimmed, "Settings")) {
			break
		}
		if !inStreams || strings.ContainsAny(line, "<>") {
			continue
		}
		if m := rxStream.FindStringSubmatch(line); len(m) >= 3 {
			id := m[1]
			name := strings.ToLower(m[2])
			if strings.Contains(name, "desktop waifu") || strings.Contains(name, "godot") || strings.Contains(name, "piper") || strings.Contains(name, "speech") {
				continue
			}
			streams = append(streams, audioStream{id: id, name: name})
		}
	}
	return streams
}

func getStreamVolume(id string) (string, bool) {
	out, err := exec.Command("wpctl", "get-volume", id).Output()
	if err != nil {
		return "", false
	}
	fields := strings.Fields(string(out))
	if len(fields) < 2 {
		return "", false
	}
	if _, err := strconv.ParseFloat(fields[1], 64); err != nil {
		return "", false
	}
	return fields[1], true
}

// AudioLevel returns a rough output energy (0.00..1.00) on Linux using wpctl/PipeWire.
func AudioLevel() (string, int) {
	if out, err := exec.Command("wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@").Output(); err == nil {
		if strings.Contains(string(out), "MUTED") {
			return "0.00", 0
		}
		fields := strings.Fields(string(out))
		if len(fields) >= 2 {
			if v, err := strconv.ParseFloat(fields[1], 64); err == nil {
				if v < 0 {
					v = 0
				} else if v > 1 {
					v = 1
				}
				return fmt.Sprintf("%.2f", v), 0
			}
		}
	}
	return "0.00", 0
}
