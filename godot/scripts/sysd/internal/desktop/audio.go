package desktop

import (
	"fmt"
	"os/exec"
	"regexp"
	"strconv"
	"strings"
	"sync"
)

var (
	duckMu    sync.Mutex
	savedVols = map[string]string{}
	rxStream  = regexp.MustCompile(`^\s*(\d+)\.\s+(.+?)\s*$`)
)

func DuckAudio() (string, int) {
	duckMu.Lock()
	defer duckMu.Unlock()

	for _, st := range listOtherAudioStreams() {
		if _, exists := savedVols[st.id]; !exists {
			if vol, ok := getStreamVolume(st.id); ok {
				savedVols[st.id] = vol
			}
		}
		if origStr, ok := savedVols[st.id]; ok {
			if orig, err := strconv.ParseFloat(origStr, 64); err == nil && orig > 0.05 {
				target := orig * 0.25
				if target > 0.25 {
					target = 0.25
				}
				if target < 0.05 {
					target = 0.05
				}
				_ = exec.Command("wpctl", "set-volume", st.id, fmt.Sprintf("%.2f", target)).Run()
			}
		}
	}
	return "ducked", 0
}

func UnduckAudio() (string, int) {
	duckMu.Lock()
	defer duckMu.Unlock()

	for id, orig := range savedVols {
		_ = exec.Command("wpctl", "set-volume", id, orig).Run()
	}
	savedVols = map[string]string{}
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
