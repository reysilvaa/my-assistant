//go:build windows

package desktop

import (
	"fmt"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"
	"unsafe"
)

var (
	modOle32             = syscall.NewLazyDLL("ole32.dll")
	procCoInitializeEx   = modOle32.NewProc("CoInitializeEx")
	procCoUninitialize   = modOle32.NewProc("CoUninitialize")
	procCoCreateInstance = modOle32.NewProc("CoCreateInstance")

	clsidMMDeviceEnumerator = guid{0xBCDE0395, 0xE52F, 0x467C, [8]byte{0x8E, 0x3D, 0xC4, 0x57, 0x92, 0x91, 0x69, 0x2E}}
	iidIMMDeviceEnumerator  = guid{0xA95664D2, 0x9614, 0x4F35, [8]byte{0xA7, 0x46, 0xDE, 0x8D, 0xB6, 0x36, 0x17, 0xE6}}
	iidIAudioSessionMgr2    = guid{0x77AA99A0, 0x1BD6, 0x484F, [8]byte{0x8B, 0xC7, 0x2C, 0x65, 0x4C, 0x9A, 0x9B, 0x6F}}
	iidIAudioSessionCtrl2   = guid{0xBFB7FF88, 0x7239, 0x4FC9, [8]byte{0x8F, 0xA2, 0x07, 0xC9, 0x50, 0xBE, 0x9C, 0x6D}}
	iidISimpleAudioVolume   = guid{0x87CE5498, 0x68D6, 0x44E5, [8]byte{0x92, 0x15, 0x6D, 0xA4, 0x7E, 0xF8, 0x83, 0xD8}}
	iidIAudioMeterInfo      = guid{0xC02216F6, 0x8C67, 0x4B5B, [8]byte{0x9D, 0x00, 0xD0, 0x08, 0xE7, 0x3E, 0x00, 0x64}}
	iidIAudioEndpointVolume = guid{0x5CDF2C82, 0x841E, 0x4546, [8]byte{0x97, 0x22, 0x0C, 0xF7, 0x40, 0x78, 0x22, 0x9A}}

	duckMu    sync.Mutex
	duckTimer *time.Timer
	savedVols = map[uint32]float32{}
)

type guid struct {
	Data1 uint32
	Data2 uint16
	Data3 uint16
	Data4 [8]byte
}

func vtbl(obj uintptr, idx uintptr) uintptr {
	return *(*uintptr)(unsafe.Pointer(*(*uintptr)(unsafe.Pointer(obj)) + idx*unsafe.Sizeof(uintptr(0))))
}

func comRelease(obj uintptr) {
	if obj != 0 {
		syscall.SyscallN(vtbl(obj, 2), obj)
	}
}

func withAudioSessions(fn func(pid uint32, volObj uintptr)) {
	hr, _, _ := procCoInitializeEx.Call(0, 0) // COINIT_MULTITHREADED
	if hr == 0 || hr == 1 {
		defer procCoUninitialize.Call()
	}
	var enumerator uintptr
	r, _, _ := procCoCreateInstance.Call(
		uintptr(unsafe.Pointer(&clsidMMDeviceEnumerator)), 0, 23, // CLSCTX_ALL
		uintptr(unsafe.Pointer(&iidIMMDeviceEnumerator)),
		uintptr(unsafe.Pointer(&enumerator)),
	)
	if r != 0 || enumerator == 0 {
		return
	}
	defer comRelease(enumerator)

	var device uintptr
	// IMMDeviceEnumerator::GetDefaultAudioEndpoint (vtbl 4): eRender=0, eConsole=0
	if r, _, _ := syscall.SyscallN(vtbl(enumerator, 4), enumerator, 0, 0, uintptr(unsafe.Pointer(&device))); r != 0 || device == 0 {
		return
	}
	defer comRelease(device)

	var mgr uintptr
	// IMMDevice::Activate (vtbl 3)
	if r, _, _ := syscall.SyscallN(vtbl(device, 3), device, uintptr(unsafe.Pointer(&iidIAudioSessionMgr2)), 23, 0, uintptr(unsafe.Pointer(&mgr))); r != 0 || mgr == 0 {
		return
	}
	defer comRelease(mgr)

	var sessEnum uintptr
	// IAudioSessionManager2::GetSessionEnumerator (vtbl 5)
	if r, _, _ := syscall.SyscallN(vtbl(mgr, 5), mgr, uintptr(unsafe.Pointer(&sessEnum))); r != 0 || sessEnum == 0 {
		return
	}
	defer comRelease(sessEnum)

	var count int32
	// IAudioSessionEnumerator::GetCount (vtbl 3)
	if r, _, _ := syscall.SyscallN(vtbl(sessEnum, 3), sessEnum, uintptr(unsafe.Pointer(&count))); r != 0 {
		return
	}
	for i := int32(0); i < count; i++ {
		var ctrl uintptr
		// IAudioSessionEnumerator::GetSession (vtbl 4)
		if r, _, _ := syscall.SyscallN(vtbl(sessEnum, 4), sessEnum, uintptr(i), uintptr(unsafe.Pointer(&ctrl))); r != 0 || ctrl == 0 {
			continue
		}
		var ctrl2, volObj uintptr
		// QueryInterface (vtbl 0)
		syscall.SyscallN(vtbl(ctrl, 0), ctrl, uintptr(unsafe.Pointer(&iidIAudioSessionCtrl2)), uintptr(unsafe.Pointer(&ctrl2)))
		syscall.SyscallN(vtbl(ctrl, 0), ctrl, uintptr(unsafe.Pointer(&iidISimpleAudioVolume)), uintptr(unsafe.Pointer(&volObj)))
		comRelease(ctrl)
		if ctrl2 != 0 && volObj != 0 {
			var pid uint32
			// IAudioSessionControl2::GetProcessId (vtbl 14)
			if r, _, _ := syscall.SyscallN(vtbl(ctrl2, 14), ctrl2, uintptr(unsafe.Pointer(&pid))); r == 0 && pid != 0 {
				name := strings.ToLower(filepath.Base(winGetProcessName(pid)))
				if !strings.Contains(name, "godot") && !strings.Contains(name, "python") && !strings.Contains(name, "piper") {
					fn(pid, volObj)
				}
			}
		}
		comRelease(ctrl2)
		comRelease(volObj)
	}
}

func DuckAudio() (string, int) {
	duckMu.Lock()
	defer duckMu.Unlock()

	withAudioSessions(func(pid uint32, volObj uintptr) {
		var cur float32
		// ISimpleAudioVolume::GetMasterVolume (vtbl 4)
		if r, _, _ := syscall.SyscallN(vtbl(volObj, 4), volObj, uintptr(unsafe.Pointer(&cur))); r != 0 {
			return
		}
		if _, exists := savedVols[pid]; !exists && cur > 0.40 {
			savedVols[pid] = cur
		}
		if orig, ok := savedVols[pid]; ok && orig > 0.40 {
			target := orig * 0.72
			if target < 0.55 {
				target = 0.55
			}
			// ISimpleAudioVolume::SetMasterVolume (vtbl 3)
			syscall.SyscallN(vtbl(volObj, 3), volObj, uintptr(*(*uint32)(unsafe.Pointer(&target))), 0)
		}
	})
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
	if len(savedVols) == 0 {
		return "unducked", 0
	}
	withAudioSessions(func(pid uint32, volObj uintptr) {
		if orig, ok := savedVols[pid]; ok {
			syscall.SyscallN(vtbl(volObj, 3), volObj, uintptr(*(*uint32)(unsafe.Pointer(&orig))), 0)
		}
	})
	savedVols = map[uint32]float32{}
	return "unducked", 0
}

// AudioLevel returns real-time output peak (0.00..1.00) via WASAPI IAudioMeterInformation.
func AudioLevel() (string, int) {
	hr, _, _ := procCoInitializeEx.Call(0, 0)
	if hr == 0 || hr == 1 {
		defer procCoUninitialize.Call()
	}
	var enumerator uintptr
	if r, _, _ := procCoCreateInstance.Call(
		uintptr(unsafe.Pointer(&clsidMMDeviceEnumerator)), 0, 23,
		uintptr(unsafe.Pointer(&iidIMMDeviceEnumerator)),
		uintptr(unsafe.Pointer(&enumerator)),
	); r != 0 || enumerator == 0 {
		return "0.00", 0
	}
	defer comRelease(enumerator)

	var device uintptr
	if r, _, _ := syscall.SyscallN(vtbl(enumerator, 4), enumerator, 0, 0, uintptr(unsafe.Pointer(&device))); r != 0 || device == 0 {
		return "0.00", 0
	}
	defer comRelease(device)

	var meter uintptr
	if r, _, _ := syscall.SyscallN(vtbl(device, 3), device, uintptr(unsafe.Pointer(&iidIAudioMeterInfo)), 23, 0, uintptr(unsafe.Pointer(&meter))); r != 0 || meter == 0 {
		return "0.00", 0
	}
	defer comRelease(meter)

	var peak float32
	if r, _, _ := syscall.SyscallN(vtbl(meter, 3), meter, uintptr(unsafe.Pointer(&peak))); r != 0 {
		return "0.00", 0
	}
	if peak < 0 {
		peak = 0
	} else if peak > 1 {
		peak = 1
	}
	return fmt.Sprintf("%.2f", peak), 0
}

func withEndpointVol(fn func(epv uintptr) error) error {
	hr, _, _ := procCoInitializeEx.Call(0, 0)
	if hr == 0 || hr == 1 {
		defer procCoUninitialize.Call()
	}
	var enumerator, device, epv uintptr
	if r, _, _ := procCoCreateInstance.Call(uintptr(unsafe.Pointer(&clsidMMDeviceEnumerator)), 0, 23, uintptr(unsafe.Pointer(&iidIMMDeviceEnumerator)), uintptr(unsafe.Pointer(&enumerator))); r != 0 || enumerator == 0 {
		return fmt.Errorf("wasapi enumerator failed")
	}
	defer comRelease(enumerator)
	if r, _, _ := syscall.SyscallN(vtbl(enumerator, 4), enumerator, 0, 0, uintptr(unsafe.Pointer(&device))); r != 0 || device == 0 {
		return fmt.Errorf("wasapi default device failed")
	}
	defer comRelease(device)
	if r, _, _ := syscall.SyscallN(vtbl(device, 3), device, uintptr(unsafe.Pointer(&iidIAudioEndpointVolume)), 23, 0, uintptr(unsafe.Pointer(&epv))); r != 0 || epv == 0 {
		return fmt.Errorf("wasapi endpoint volume failed")
	}
	defer comRelease(epv)
	return fn(epv)
}

func GetMasterVolume() (string, error) {
	var out string
	err := withEndpointVol(func(epv uintptr) error {
		var lvl float32
		var muted int32
		if r, _, _ := syscall.SyscallN(vtbl(epv, 9), epv, uintptr(unsafe.Pointer(&lvl))); r != 0 {
			return fmt.Errorf("get volume failed")
		}
		syscall.SyscallN(vtbl(epv, 15), epv, uintptr(unsafe.Pointer(&muted)))
		out = fmt.Sprintf("Volume: %.2f", lvl)
		if muted != 0 {
			out += " [MUTED]"
		}
		return nil
	})
	return out, err
}

func SetMasterVolume(pct int) error {
	if pct > 100 {
		pct = 100
	}
	lvl := float32(pct) / 100.0
	return withEndpointVol(func(epv uintptr) error {
		if r, _, _ := syscall.SyscallN(vtbl(epv, 7), epv, uintptr(*(*uint32)(unsafe.Pointer(&lvl))), 0); r != 0 {
			return fmt.Errorf("set volume failed")
		}
		return nil
	})
}

func ToggleMasterMute() error {
	return withEndpointVol(func(epv uintptr) error {
		var muted int32
		if r, _, _ := syscall.SyscallN(vtbl(epv, 15), epv, uintptr(unsafe.Pointer(&muted))); r != 0 {
			return fmt.Errorf("get mute failed")
		}
		next := uintptr(1)
		if muted != 0 {
			next = 0
		}
		if r, _, _ := syscall.SyscallN(vtbl(epv, 14), epv, next, 0); r != 0 {
			return fmt.Errorf("set mute failed")
		}
		return nil
	})
}
