//go:build !windows

package desktop

import (
	"encoding/binary"
	"encoding/json"
	"fmt"
	"math"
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

var (
	meterMu      sync.Mutex
	meterRunning bool
	meterLastReq time.Time
	meterRMS     float64
	meterBass    float64
	meterBPM     float64 = 120.0
	meterBeat    float64
)

func startAudioMeterLocked() {
	meterRunning = true
	go func() {
		defer func() {
			meterMu.Lock()
			meterRunning = false
			meterRMS = 0
			meterBass = 0
			meterBPM = 120.0
			meterBeat = 0
			meterMu.Unlock()
		}()
		cmd := exec.Command("parec", "--format=s16le", "--rate=8000", "--channels=1", "--latency-msec=40", "-d", "@DEFAULT_MONITOR@")
		stdout, err := cmd.StdoutPipe()
		if err != nil || cmd.Start() != nil {
			return
		}
		defer func() {
			_ = cmd.Process.Kill()
			_ = cmd.Wait()
		}()
		buf := make([]byte, 640) // 320 samples = 40ms @ 8kHz
		lp, bassAvg, beatPulse, bpm := 0.0, 0.25, 0.0, 120.0
		peakRMS, peakBass := 0.015, 0.012
		var lastBeat time.Time
		var intervals [8]float64
		ivIdx, ivCount := 0, 0
		const alpha = 0.14 // ~180Hz low-pass for bass/kick dentuman
		for {
			meterMu.Lock()
			idle := time.Since(meterLastReq) > 6*time.Second
			meterMu.Unlock()
			if idle {
				return
			}
			n, err := stdout.Read(buf)
			if err != nil || n < 2 {
				return
			}
			samples := n / 2
			var sumSq, bassSq float64
			for i := 0; i < samples; i++ {
				s := float64(int16(binary.LittleEndian.Uint16(buf[i*2:]))) / 32768.0
				sumSq += s * s
				lp += alpha * (s - lp)
				bassSq += lp * lp
			}
			rawRMS := math.Sqrt(sumSq / float64(samples))
			rawBass := math.Sqrt(bassSq / float64(samples))
			peakRMS = math.Max(0.006, math.Max(rawRMS, peakRMS*0.985))
			peakBass = math.Max(0.005, math.Max(rawBass, peakBass*0.985))
			rms := math.Min(1.0, rawRMS/peakRMS)
			bass := math.Min(1.0, rawBass/peakBass)
			if rawRMS < 0.0015 {
				rms, bass = 0, 0
			}
			beatPulse *= 0.62
			now := time.Now()
			if bass > bassAvg*1.28 && bass > 0.35 && (lastBeat.IsZero() || now.Sub(lastBeat) >= 250*time.Millisecond) {
				beatPulse = 1.0
				if !lastBeat.IsZero() {
					dt := now.Sub(lastBeat).Seconds()
					if dt >= 0.25 && dt <= 1.2 {
						intervals[ivIdx] = dt
						ivIdx = (ivIdx + 1) % len(intervals)
						if ivCount < len(intervals) {
							ivCount++
						}
						var sum float64
						for j := 0; j < ivCount; j++ {
							sum += intervals[j]
						}
						est := 60.0 / (sum / float64(ivCount))
						bpm = bpm*0.7 + math.Max(65, math.Min(200, est))*0.3
					}
				}
				lastBeat = now
			}
			bassAvg = bassAvg*0.88 + bass*0.12
			meterMu.Lock()
			meterRMS = rms
			meterBass = bass
			meterBPM = bpm
			meterBeat = beatPulse
			meterMu.Unlock()
		}
	}()
}

// AudioLevel returns live wave RMS, bass, estimated BPM, and beat pulse ("<rms> <bass> <bpm> <beat>").
func AudioLevel() (string, int) {
	meterMu.Lock()
	meterLastReq = time.Now()
	if !meterRunning {
		startAudioMeterLocked()
	}
	rms, bass, bpm, beat := meterRMS, meterBass, meterBPM, meterBeat
	meterMu.Unlock()
	return fmt.Sprintf("%.2f %.2f %.0f %.2f", rms, bass, bpm, beat), 0
}

func GetMasterVolume() (string, error) {
	out, err := exec.Command("wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@").Output()
	if err != nil {
		return "", fmt.Errorf("wpctl unavailable")
	}
	return strings.TrimSpace(string(out)), nil
}

func SetMasterVolume(pct int) error {
	return exec.Command("wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", fmt.Sprintf("%d%%", pct)).Run()
}

func ToggleMasterMute() error {
	return exec.Command("wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle").Run()
}
