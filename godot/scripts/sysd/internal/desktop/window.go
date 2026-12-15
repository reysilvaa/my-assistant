package desktop

import (
	"os/exec"
	"strconv"
	"strings"
	"time"
)

const AssistantWS = 1

func EnsureWorkspace() {
	out, err := exec.Command("wmctrl", "-d").Output()
	if err != nil {
		return
	}
	lines := 0
	for _, l := range strings.Split(string(out), "\n") {
		if strings.TrimSpace(l) != "" {
			lines++
		}
	}
	if lines > AssistantWS {
		return
	}
	_ = exec.Command("wmctrl", "-n", strconv.Itoa(AssistantWS+1)).Run()
	time.Sleep(200 * time.Millisecond)
}

func MoveToWaifuWorkspace() {
	for range 20 {
		out, err := exec.Command("wmctrl", "-lp").Output()
		if err == nil {
			for _, line := range strings.Split(string(out), "\n") {
				parts := strings.Fields(line)
				if len(parts) < 3 {
					continue
				}
				wid, pidStr := parts[0], parts[2]
				if isWaifuWindow(pidStr) {
					_ = exec.Command("wmctrl", "-i", "-r", wid, "-t", strconv.Itoa(AssistantWS)).Run()
					return
				}
			}
		}
		time.Sleep(250 * time.Millisecond)
	}
}

func isWaifuWindow(pidStr string) bool {
	out, err := exec.Command("xprop", "-id", pidStr).Output()
	_ = out
	_ = err
	if out2, err2 := exec.Command("ps", "-p", pidStr, "-o", "args=").Output(); err2 == nil {
		if strings.Contains(string(out2), "waifu-brave") {
			return true
		}
	}
	return false
}

func MinimizeAll() (string, int) {
	cur := currentDesktop()
	out, err := exec.Command("wmctrl", "-l").Output()
	if err != nil {
		return "Failed to list windows", 1
	}
	count := 0
	for _, line := range strings.Split(string(out), "\n") {
		f := strings.Fields(line)
		if len(f) < 4 || f[1] != cur {
			continue
		}
		wid := f[0]
		title := strings.Join(f[3:], " ")
		tl := strings.ToLower(title)
		if strings.Contains(tl, "desktop waifu") || strings.HasPrefix(tl, "xfce4-panel") || tl == "desktop" || strings.HasPrefix(tl, "datetimeconky") {
			continue
		}
		if exec.Command("xdotool", "windowminimize", wid).Run() == nil {
			count++
		}
	}
	return "Minimized " + strconv.Itoa(count) + " windows", 0
}

func SleepLaptop() (string, int) {
	go func() {
		time.Sleep(2500 * time.Millisecond)
		_ = exec.Command("systemctl", "suspend").Run()
	}()
	return "Sleeping laptop in 2.5s", 0
}

func currentDesktop() string {
	out, err := exec.Command("wmctrl", "-d").Output()
	if err != nil {
		return "0"
	}
	for _, line := range strings.Split(string(out), "\n") {
		f := strings.Fields(line)
		if len(f) >= 2 && f[1] == "*" {
			return f[0]
		}
	}
	return "0"
}

func SummonWindow(query string) {
	cur := currentDesktop()
	out, err := exec.Command("wmctrl", "-lG").Output()
	if err != nil {
		return
	}
	q := strings.ToLower(strings.TrimSpace(query))
	var wid, waifuID string
	var wx, wy, ww, wh int
	hasWaifu := false

	for _, line := range strings.Split(string(out), "\n") {
		f := strings.Fields(line)
		if len(f) < 8 {
			continue
		}
		id, ws := f[0], f[1]
		title := strings.Join(f[7:], " ")
		tl := strings.ToLower(title)
		if strings.Contains(tl, "desktop waifu") {
			waifuID = id
			wx, _ = strconv.Atoi(f[2])
			wy, _ = strconv.Atoi(f[3])
			ww, _ = strconv.Atoi(f[4])
			wh, _ = strconv.Atoi(f[5])
			hasWaifu = true
			continue
		}
		if ws != cur {
			continue
		}
		if isProtectedTitle(tl) {
			continue
		}
		if q == "" || strings.Contains(tl, q) {
			wid = id
		}
	}
	if wid == "" {
		return
	}
	_ = exec.Command("wmctrl", "-i", "-r", wid, "-b", "remove,maximized_vert,maximized_horz,hidden").Run()
	scrW, scrH := 1366, 768
	if gOut, err := exec.Command("xdotool", "getdisplaygeometry").Output(); err == nil {
		gf := strings.Fields(string(gOut))
		if len(gf) >= 2 {
			if w, e := strconv.Atoi(gf[0]); e == nil && w > 0 {
				scrW = w
			}
			if h, e := strconv.Atoi(gf[1]); e == nil && h > 0 {
				scrH = h
			}
		}
	}
	winW := scrW * 56 / 100
	winH := scrH * 68 / 100
	tx := scrW - winW - 60
	ty := scrH - winH - 80
	if hasWaifu && ww > 0 {
		tx = (wx + ww/2) - winW/2
		ty = (wy + wh/2) - winH/2
	}
	if tx < 20 {
		tx = 20
	}
	if ty < 40 {
		ty = 40
	}
	if tx+winW > scrW-20 {
		tx = scrW - winW - 20
	}
	if ty+winH > scrH-40 {
		ty = scrH - winH - 40
	}
	_ = exec.Command("wmctrl", "-i", "-a", wid).Run()
	_ = exec.Command("wmctrl", "-i", "-r", wid, "-e", "0,"+strconv.Itoa(tx)+","+strconv.Itoa(ty)+","+strconv.Itoa(winW)+","+strconv.Itoa(winH)).Run()
	if waifuID != "" {
		_ = exec.Command("wmctrl", "-i", "-r", waifuID, "-b", "add,above").Run()
	}
}

func CloseWindows(query string) (string, int) {
	cur := currentDesktop()
	out, err := exec.Command("wmctrl", "-l").Output()
	if err != nil {
		return "No matching window", 0
	}
	q := strings.ToLower(strings.TrimSpace(query))
	var closed []string
	for _, line := range strings.Split(string(out), "\n") {
		f := strings.Fields(line)
		if len(f) < 4 || f[1] != cur {
			continue
		}
		wid := f[0]
		title := strings.Join(f[3:], " ")
		tl := strings.ToLower(title)
		if isProtectedTitle(tl) || strings.Contains(tl, "desktop waifu") {
			continue
		}
		if q == "all" || q == "" || strings.Contains(tl, q) {
			if exec.Command("wmctrl", "-i", "-c", wid).Run() == nil {
				closed = append(closed, title)
			}
		}
	}
	if len(closed) == 0 {
		return "No matching window", 0
	}
	return "Closed: " + strings.Join(closed, ", "), 0
}

func isProtectedTitle(tl string) bool {
	for _, p := range []string{"xfce4-panel", "desktop", "datetimeconky", "cloudflare one client"} {
		if strings.HasPrefix(tl, p) {
			return true
		}
	}
	return false
}
