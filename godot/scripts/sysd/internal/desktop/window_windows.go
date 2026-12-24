//go:build windows

package desktop

import (
	"os/exec"
	"strconv"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

var (
	procShowWindow          = modUser32.NewProc("ShowWindow")
	procSetForegroundWindow = modUser32.NewProc("SetForegroundWindow")
	procMoveWindow          = modUser32.NewProc("MoveWindow")
	procGetWindowRect       = modUser32.NewProc("GetWindowRect")
	procGetSystemMetrics    = modUser32.NewProc("GetSystemMetrics")
	procSetWindowPos        = modUser32.NewProc("SetWindowPos")
	procPostMessageW        = modUser32.NewProc("PostMessageW")
)

const (
	swMinimize     = 6
	swRestore      = 9
	wmClose        = 0x0010
	smCXScreen     = 0
	smCYScreen     = 1
	hwndTopmost    = ^uintptr(0) // -1
	swpNoMove      = 0x0002
	swpNoSize      = 0x0001
	swpNoActivate  = 0x0010
)

type winRect struct {
	Left, Top, Right, Bottom int32
}

const AssistantWS = 1

func EnsureWorkspace() {}

func MoveToWaifuWorkspace() {}

func MinimizeAll() (string, int) {
	count := 0
	for _, w := range winListVisibleWindows() {
		tl := strings.ToLower(w.title)
		if isProtectedTitle(tl) || strings.Contains(tl, "desktop waifu") {
			continue
		}
		procShowWindow.Call(w.hwnd, swMinimize)
		count++
	}
	return "Minimized " + strconv.Itoa(count) + " windows", 0
}

func SleepLaptop() (string, int) {
	go func() {
		time.Sleep(2500 * time.Millisecond)
		cmd := exec.Command("rundll32.exe", "powrprof.dll,SetSuspendState", "0,1,0")
		cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
		_ = cmd.Run()
	}()
	return "Sleeping laptop in 2.5s", 0
}

func SummonWindow(query string) {
	q := strings.ToLower(strings.TrimSpace(query))
	var targetHWND, waifuHWND uintptr
	var wx, wy, ww, wh int
	hasWaifu := false

	for _, w := range winListVisibleWindows() {
		tl := strings.ToLower(w.title)
		if strings.Contains(tl, "desktop waifu") {
			waifuHWND = w.hwnd
			var rc winRect
			if r, _, _ := procGetWindowRect.Call(w.hwnd, uintptr(unsafe.Pointer(&rc))); r != 0 {
				wx, wy = int(rc.Left), int(rc.Top)
				ww, wh = int(rc.Right-rc.Left), int(rc.Bottom-rc.Top)
				hasWaifu = true
			}
			continue
		}
		if isProtectedTitle(tl) {
			continue
		}
		if q == "" || strings.Contains(tl, q) {
			targetHWND = w.hwnd
		}
	}
	if targetHWND == 0 {
		return
	}
	procShowWindow.Call(targetHWND, swRestore)
	scrW, _, _ := procGetSystemMetrics.Call(smCXScreen)
	scrH, _, _ := procGetSystemMetrics.Call(smCYScreen)
	if scrW == 0 {
		scrW = 1920
	}
	if scrH == 0 {
		scrH = 1080
	}
	winW := int(scrW) * 56 / 100
	winH := int(scrH) * 68 / 100
	tx := int(scrW) - winW - 60
	ty := int(scrH) - winH - 80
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
	if tx+winW > int(scrW)-20 {
		tx = int(scrW) - winW - 20
	}
	if ty+winH > int(scrH)-40 {
		ty = int(scrH) - winH - 40
	}
	procSetForegroundWindow.Call(targetHWND)
	procMoveWindow.Call(targetHWND, uintptr(tx), uintptr(ty), uintptr(winW), uintptr(winH), 1)
	if waifuHWND != 0 {
		procSetWindowPos.Call(waifuHWND, hwndTopmost, 0, 0, 0, 0, swpNoMove|swpNoSize|swpNoActivate)
	}
}

func CloseWindows(query string) (string, int) {
	q := strings.ToLower(strings.TrimSpace(query))
	var closed []string
	for _, w := range winListVisibleWindows() {
		tl := strings.ToLower(w.title)
		if isProtectedTitle(tl) || strings.Contains(tl, "desktop waifu") {
			continue
		}
		if q == "all" || q == "" || strings.Contains(tl, q) {
			procPostMessageW.Call(w.hwnd, wmClose, 0, 0)
			closed = append(closed, w.title)
		}
	}
	if len(closed) == 0 {
		return "No matching window", 0
	}
	return "Closed: " + strings.Join(closed, ", "), 0
}
