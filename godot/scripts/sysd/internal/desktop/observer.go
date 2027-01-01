//go:build !windows

package desktop

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
)

func Screenshot(outPath string) (string, int) {
	if outPath == "" {
		return "", 2
	}
	_ = os.Remove(outPath)
	cands := [][]string{
		{"scrot", "-o", outPath},
		{"import", "-window", "root", outPath},
		{"grim", outPath},
		{"gnome-screenshot", "-f", outPath},
	}
	for _, c := range cands {
		if _, err := exec.LookPath(c[0]); err != nil {
			continue
		}
		_ = exec.Command(c[0], c[1:]...).Run()
		if info, err := os.Stat(outPath); err == nil && info.Size() > 0 {
			return outPath, 0
		}
	}
	return "", 1
}

func MusicPlaying() (string, int) {
	if _, err := exec.LookPath("wpctl"); err == nil {
		out, _ := exec.Command("wpctl", "status").Output()
		inStreams := false
		app := ""
		for _, line := range strings.Split(string(out), "\n") {
			if strings.Contains(line, "Streams:") {
				inStreams = true
				continue
			}
			if inStreams && (strings.HasPrefix(strings.TrimSpace(line), "Video") || strings.HasPrefix(strings.TrimSpace(line), "Settings")) {
				inStreams = false
			}
			if !inStreams {
				continue
			}
			if strings.Contains(line, ". ") && !strings.ContainsAny(line, "<>") {
				app = strings.ToLower(line)
				continue
			}
			if strings.Contains(line, "playback_") && strings.Contains(line, "[active]") {
				ignored := false
				for _, skip := range []string{"godot", "desktop waifu", "chelsea", "piper", "speech", "telegram", "discord", "whatsapp", "canberra", "notify"} {
					if strings.Contains(app, skip) {
						ignored = true
						break
					}
				}
				if !ignored {
					meterMu.Lock()
					silent := meterRunning && meterRMS < 0.005
					meterMu.Unlock()
					if silent {
						return "0", 0
					}
					return "1|" + detectMusicVibe(), 0
				}
			}
		}
		return "0", 0
	}
	return "0", 0
}

func listWindowTitles() []string {
	var out []string
	if raw, err := exec.Command("wmctrl", "-l").Output(); err == nil {
		for _, l := range strings.Split(string(raw), "\n") {
			if l = strings.TrimSpace(l); l != "" {
				out = append(out, l)
			}
		}
	}
	return out
}

func collectObs(snapshot bool) obsData {
	var d obsData
	var wid, pid string
	if w, err := exec.Command("xdotool", "getactivewindow").Output(); err == nil {
		wid = strings.TrimSpace(string(w))
	}
	if wid != "" {
		if a, err := exec.Command("xdotool", "getwindowname", wid).Output(); err == nil {
			d.act = strings.TrimSpace(string(a))
		}
		if p, err := exec.Command("xdotool", "getwindowpid", wid).Output(); err == nil {
			pid = strings.TrimSpace(string(p))
		}
		if pid != "" {
			if c, err := exec.Command("ps", "-p", pid, "-o", "comm=").Output(); err == nil {
				d.app = strings.TrimSpace(string(c))
			}
		}
	}
	if pid != "" {
		if cwd, err := os.Readlink("/proc/" + pid + "/cwd"); err == nil {
			home, _ := os.UserHomeDir()
			if cwd != "" && cwd != home && cwd != "/" {
				brOut, _ := exec.Command("git", "-C", cwd, "rev-parse", "--abbrev-ref", "HEAD").Output()
				br := strings.TrimSpace(string(brOut))
				d.proj = filepath.Base(cwd)
				if br != "" {
					stOut, _ := exec.Command("git", "-C", cwd, "status", "--porcelain").Output()
					dirty := 0
					for _, l := range strings.Split(strings.TrimSpace(string(stOut)), "\n") {
						if l != "" {
							dirty++
						}
					}
					if dirty > 0 {
						d.proj += fmt.Sprintf("(%s,%dM)", br, dirty)
					} else {
						d.proj += "(" + br + ")"
					}
				}
			}
		}
	}
	if snapshot {
		d.bat, d.batSt = readBattery()
		d.ram = readRAM()
		d.temp = readCPUTemp()
		d.topProc = readTopProc()
		return d
	}
	cur := currentDesktop()
	if wOut, err := exec.Command("wmctrl", "-l").Output(); err == nil {
		for _, line := range strings.Split(string(wOut), "\n") {
			f := strings.Fields(line)
			if len(f) < 4 || f[1] != cur {
				continue
			}
			title := strings.Join(f[3:], " ")
			if !strings.Contains(strings.ToLower(title), "desktop waifu") {
				d.wins = append(d.wins, title)
			}
		}
	}
	if len(d.wins) > 5 {
		d.wins = d.wins[len(d.wins)-5:]
	}
	d.typ, d.clicks = readInputActivity()
	return d
}

func readInputActivity() (string, int) {
	if os.Getenv("XDG_SESSION_TYPE") == "wayland" {
		return "tidak mengetik", 0
	}
	out, _ := exec.Command("timeout", "1.5s", "stdbuf", "-oL", "xinput", "test-xi2", "--root").Output()
	s := string(out)
	keys := strings.Count(s, "RawKeyPress")
	clicks := strings.Count(s, "RawButtonPress")
	if keys >= 6 {
		return fmt.Sprintf("ngetik cepat (%d tombol/1.5d)", keys), clicks
	}
	if keys >= 1 {
		return fmt.Sprintf("lagi ngetik (%d tombol/1.5d)", keys), clicks
	}
	return "tidak mengetik", clicks
}

func readBattery() (string, string) {
	for _, b := range []string{"BAT0", "BAT1"} {
		capB, err := os.ReadFile("/sys/class/power_supply/" + b + "/capacity")
		if err != nil {
			continue
		}
		stB, _ := os.ReadFile("/sys/class/power_supply/" + b + "/status")
		return strings.TrimSpace(string(capB)), strings.TrimSpace(string(stB))
	}
	return "?", "?"
}

func readRAM() string {
	b, err := os.ReadFile("/proc/meminfo")
	if err != nil {
		return "?"
	}
	var total, avail float64
	for _, line := range strings.Split(string(b), "\n") {
		f := strings.Fields(line)
		if len(f) < 2 {
			continue
		}
		v, _ := strconv.ParseFloat(f[1], 64)
		if f[0] == "MemTotal:" {
			total = v
		} else if f[0] == "MemAvailable:" {
			avail = v
		}
	}
	if total <= 0 {
		return "?"
	}
	return fmt.Sprintf("%.0f%%", ((total-avail)/total)*100.0)
}

func readCPUTemp() string {
	zones, _ := filepath.Glob("/sys/class/thermal/thermal_zone*/temp")
	maxC := 0
	for _, z := range zones {
		if b, err := os.ReadFile(z); err == nil {
			if v, err := strconv.Atoi(strings.TrimSpace(string(b))); err == nil && v > 1000 && v < 130000 {
				if c := v / 1000; c > maxC {
					maxC = c
				}
			}
		}
	}
	if maxC <= 0 {
		return ""
	}
	return fmt.Sprintf("%dC", maxC)
}

func readTopProc() string {
	out, err := exec.Command("ps", "-eo", "comm,%mem", "--sort=-%mem", "--no-headers").Output()
	if err != nil {
		return ""
	}
	var top []string
	for _, line := range strings.Split(string(out), "\n") {
		f := strings.Fields(line)
		if len(f) >= 2 && f[0] != "ps" {
			top = append(top, f[0]+"("+f[1]+"%)")
			if len(top) >= 2 {
				break
			}
		}
	}
	return strings.Join(top, ",")
}
