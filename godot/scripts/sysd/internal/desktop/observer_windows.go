//go:build windows

package desktop

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"
	"unsafe"

	"sysd/internal/browser"
)

var (
	modUser32   = syscall.NewLazyDLL("user32.dll")
	modKernel32 = syscall.NewLazyDLL("kernel32.dll")

	procGetForegroundWindow      = modUser32.NewProc("GetForegroundWindow")
	procGetWindowTextW           = modUser32.NewProc("GetWindowTextW")
	procGetWindowTextLengthW     = modUser32.NewProc("GetWindowTextLengthW")
	procGetWindowThreadProcessId = modUser32.NewProc("GetWindowThreadProcessId")
	procEnumWindows              = modUser32.NewProc("EnumWindows")
	procIsWindowVisible          = modUser32.NewProc("IsWindowVisible")
	procGetAsyncKeyState         = modUser32.NewProc("GetAsyncKeyState")

	procOpenProcess               = modKernel32.NewProc("OpenProcess")
	procCloseHandle               = modKernel32.NewProc("CloseHandle")
	procQueryFullProcessImageName = modKernel32.NewProc("QueryFullProcessImageNameW")
	procGetSystemPowerStatus      = modKernel32.NewProc("GetSystemPowerStatus")
	procGlobalMemoryStatusEx      = modKernel32.NewProc("GlobalMemoryStatusEx")
)

const processQueryLimitedInfo = 0x1000

type systemPowerStatus struct {
	ACLineStatus        byte
	BatteryFlag         byte
	BatteryLifePercent  byte
	SystemStatusFlag    byte
	BatteryLifeTime     uint32
	BatteryFullLifeTime uint32
}

type memoryStatusEx struct {
	Length               uint32
	MemoryLoad           uint32
	TotalPhys            uint64
	AvailPhys            uint64
	TotalPageFile        uint64
	AvailPageFile        uint64
	TotalVirtual         uint64
	AvailVirtual         uint64
	AvailExtendedVirtual uint64
}

func winGetWindowTitle(hwnd uintptr) string {
	n, _, _ := procGetWindowTextLengthW.Call(hwnd)
	if n == 0 {
		return ""
	}
	buf := make([]uint16, n+1)
	procGetWindowTextW.Call(hwnd, uintptr(unsafe.Pointer(&buf[0])), uintptr(len(buf)))
	return syscall.UTF16ToString(buf)
}

func winGetProcessName(pid uint32) string {
	if pid == 0 {
		return ""
	}
	h, _, _ := procOpenProcess.Call(processQueryLimitedInfo, 0, uintptr(pid))
	if h == 0 {
		return ""
	}
	defer procCloseHandle.Call(h)
	buf := make([]uint16, 260)
	size := uint32(len(buf))
	r, _, _ := procQueryFullProcessImageName.Call(h, 0, uintptr(unsafe.Pointer(&buf[0])), uintptr(unsafe.Pointer(&size)))
	if r == 0 {
		return ""
	}
	full := syscall.UTF16ToString(buf[:size])
	return strings.TrimSuffix(filepath.Base(full), filepath.Ext(full))
}

func winListVisibleWindows() []struct {
	hwnd  uintptr
	title string
} {
	var wins []struct {
		hwnd  uintptr
		title string
	}
	cb := syscall.NewCallback(func(hwnd uintptr, lparam uintptr) uintptr {
		vis, _, _ := procIsWindowVisible.Call(hwnd)
		if vis == 0 {
			return 1
		}
		t := strings.TrimSpace(winGetWindowTitle(hwnd))
		if t != "" {
			wins = append(wins, struct {
				hwnd  uintptr
				title string
			}{hwnd: hwnd, title: t})
		}
		return 1
	})
	procEnumWindows.Call(cb, 0)
	return wins
}

func Screenshot(outPath string) (string, int) {
	if outPath == "" {
		return "", 2
	}
	_ = os.Remove(outPath)
	escaped := strings.ReplaceAll(outPath, "'", "''")
	ps := fmt.Sprintf(`Add-Type -AssemblyName System.Windows.Forms,System.Drawing; $b=[System.Windows.Forms.SystemInformation]::VirtualScreen; $bmp=New-Object System.Drawing.Bitmap $b.Width,$b.Height; $g=[System.Drawing.Graphics]::FromImage($bmp); $g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size); $bmp.Save('%s',[System.Drawing.Imaging.ImageFormat]::Png); $g.Dispose(); $bmp.Dispose()`, escaped)
	cmd := exec.Command("powershell", "-NoProfile", "-WindowStyle", "Hidden", "-Command", ps)
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	_ = cmd.Run()
	if info, err := os.Stat(outPath); err == nil && info.Size() > 0 {
		return outPath, 0
	}
	return "", 1
}

func MusicPlaying() (string, int) {
	for _, t := range browser.PageTabs() {
		u := strings.ToLower(t.URL)
		if strings.Contains(u, "youtube.com/watch") || strings.Contains(u, "music.youtube") || strings.Contains(u, "spotify") || strings.Contains(u, "soundcloud") {
			return "1|" + detectMusicVibe(), 0
		}
	}
	for _, w := range winListVisibleWindows() {
		tl := strings.ToLower(w.title)
		if strings.Contains(tl, "spotify") && !strings.EqualFold(w.title, "Spotify") && !strings.EqualFold(w.title, "Spotify Free") && !strings.EqualFold(w.title, "Spotify Premium") {
			return "1|" + detectMusicVibe(), 0
		}
	}
	return "0", 0
}

func listWindowTitles() []string {
	var out []string
	for _, w := range winListVisibleWindows() {
		out = append(out, w.title)
	}
	return out
}

func collectObs(snapshot bool) obsData {
	var d obsData
	hwnd, _, _ := procGetForegroundWindow.Call()
	if hwnd != 0 {
		d.act = strings.TrimSpace(winGetWindowTitle(hwnd))
		var pid uint32
		procGetWindowThreadProcessId.Call(hwnd, uintptr(unsafe.Pointer(&pid)))
		d.app = winGetProcessName(pid)
	}
	if snapshot {
		d.bat, d.batSt = readBattery()
		d.ram = readRAM()
		return d
	}
	for _, w := range winListVisibleWindows() {
		tl := strings.ToLower(w.title)
		if strings.Contains(tl, "desktop waifu") || isProtectedTitle(tl) {
			continue
		}
		d.wins = append(d.wins, w.title)
	}
	if len(d.wins) > 5 {
		d.wins = d.wins[:5]
	}
	d.typ, d.clicks = readInputActivity()
	return d
}

func readInputActivity() (string, int) {
	// Reset LSB transition state before sampling
	for vk := 0x01; vk <= 0xFE; vk++ {
		procGetAsyncKeyState.Call(uintptr(vk))
	}
	keys := 0
	clicks := 0
	deadline := time.Now().Add(1500 * time.Millisecond)
	for time.Now().Before(deadline) {
		time.Sleep(50 * time.Millisecond)
		for vk := 0x01; vk <= 0x02; vk++ {
			st, _, _ := procGetAsyncKeyState.Call(uintptr(vk))
			if st&0x0001 != 0 {
				clicks++
			}
		}
		for vk := 0x08; vk <= 0xFE; vk++ {
			st, _, _ := procGetAsyncKeyState.Call(uintptr(vk))
			if st&0x0001 != 0 {
				keys++
			}
		}
	}
	if keys >= 6 {
		return fmt.Sprintf("ngetik cepat (%d tombol/1.5d)", keys), clicks
	}
	if keys >= 1 {
		return fmt.Sprintf("lagi ngetik (%d tombol/1.5d)", keys), clicks
	}
	return "tidak mengetik", clicks
}

func readBattery() (string, string) {
	var sps systemPowerStatus
	r, _, _ := procGetSystemPowerStatus.Call(uintptr(unsafe.Pointer(&sps)))
	if r == 0 || sps.BatteryLifePercent == 255 {
		return "?", "?"
	}
	status := "Discharging"
	if sps.ACLineStatus == 1 {
		if sps.BatteryLifePercent >= 99 {
			status = "Full"
		} else {
			status = "Charging"
		}
	}
	return fmt.Sprintf("%d", sps.BatteryLifePercent), status
}

func readRAM() string {
	var ms memoryStatusEx
	ms.Length = uint32(unsafe.Sizeof(ms))
	r, _, _ := procGlobalMemoryStatusEx.Call(uintptr(unsafe.Pointer(&ms)))
	if r == 0 || ms.TotalPhys == 0 {
		return "?"
	}
	return fmt.Sprintf("%d%%", ms.MemoryLoad)
}
