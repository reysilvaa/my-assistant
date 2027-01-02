package tools

import (
	"bufio"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"sync"
)

var (
	ocrMu  sync.Mutex
	ocrCmd *exec.Cmd
	ocrIn  io.WriteCloser
	ocrOut *bufio.Scanner
)

const ocrWorkerPy = `import sys
from rapidocr_onnxruntime import RapidOCR
ocr = RapidOCR()
sys.stdout.write("READY\n"); sys.stdout.flush()
for line in sys.stdin:
    parts = line.rstrip("\n").split("\t", 1)
    img = parts[0]
    q = parts[1].lower() if len(parts) > 1 else ""
    try:
        res, _ = ocr(img)
        for box, txt, _ in (res or []):
            if not q or q in txt.lower():
                xs = [p[0] for p in box]; ys = [p[1] for p in box]
                sys.stdout.write(f"{txt.strip()} @ ({int(sum(xs)/4)},{int(sum(ys)/4)})\n")
    except Exception:
        pass
    sys.stdout.write("<<<END>>>\n"); sys.stdout.flush()
`

func ocrPythonBin() string {
	pyBin := "python3"
	venvRel := filepath.Join(".local", "share", "pipx", "venvs", "piper-tts", "bin", "python")
	if runtime.GOOS == "windows" {
		pyBin = "python"
		venvRel = filepath.Join(".local", "share", "pipx", "venvs", "piper-tts", "Scripts", "python.exe")
	}
	if home, err := os.UserHomeDir(); err == nil {
		if p := filepath.Join(home, venvRel); func() bool { _, e := os.Stat(p); return e == nil }() {
			return p
		}
	}
	return pyBin
}

func ensureOCRLocked() error {
	if ocrCmd != nil && ocrCmd.Process != nil && ocrIn != nil && ocrOut != nil {
		return nil
	}
	c := exec.Command(ocrPythonBin(), "-u", "-c", ocrWorkerPy)
	in, err := c.StdinPipe()
	if err != nil {
		return err
	}
	out, err := c.StdoutPipe()
	if err != nil {
		_ = in.Close()
		return err
	}
	if err := c.Start(); err != nil {
		_ = in.Close()
		return err
	}
	sc := bufio.NewScanner(out)
	if !sc.Scan() || strings.TrimSpace(sc.Text()) != "READY" {
		_ = in.Close()
		_ = c.Process.Kill()
		_, _ = c.Process.Wait()
		return fmt.Errorf("rapidocr worker failed to start")
	}
	ocrCmd, ocrIn, ocrOut = c, in, sc
	return nil
}

// WarmOCR preloads the persistent RapidOCR worker in the background.
func WarmOCR() {
	ocrMu.Lock()
	defer ocrMu.Unlock()
	_ = ensureOCRLocked()
}

func runRapidOCR(imgPath, query string) ([]string, error) {
	ocrMu.Lock()
	defer ocrMu.Unlock()
	if err := ensureOCRLocked(); err != nil {
		return nil, err
	}
	if _, err := fmt.Fprintf(ocrIn, "%s\t%s\n", imgPath, query); err != nil {
		ocrCmd = nil
		return nil, err
	}
	var lines []string
	for ocrOut.Scan() {
		line := ocrOut.Text()
		if line == "<<<END>>>" {
			return lines, nil
		}
		if strings.TrimSpace(line) != "" {
			lines = append(lines, line)
		}
	}
	ocrCmd = nil
	return nil, fmt.Errorf("rapidocr worker closed")
}

func init() {
	Register(map[string]any{
		"name":        "screen",
		"description": "Read-only screen & audio state (--snapshot, --screenshot, --music, --find).",
		"inputSchema": map[string]any{
			"type": "object",
			"properties": map[string]any{
				"flag": map[string]any{"type": "string", "description": "Flag: --snapshot, --screenshot, --music, --find"},
				"args": map[string]any{"type": "array", "items": map[string]any{"type": "string"}},
			},
			"required": []string{"flag"},
		},
	}, func(args map[string]any, runBrowse, runObserve Runner) (string, bool) {
		if ArgStr(args, "flag") == "--find" {
			list := ArgStrList(args, "args")
			q := ""
			if len(list) > 0 {
				q = strings.ToLower(strings.TrimSpace(list[0]))
				if q == "*" {
					q = ""
				}
			}
			tmp := filepath.Join(os.TempDir(), "sysd_find.png")
			defer os.Remove(tmp)
			if out, code := runObserve([]string{"--screenshot", tmp}); code != 0 {
				return out, true
			}
			limit := 5
			if q == "" {
				limit = 15
			}
			if lines, err := runRapidOCR(tmp, q); err == nil {
				if len(lines) == 0 {
					return "not found", false
				}
				if len(lines) > limit {
					lines = lines[:limit]
				}
				return strings.Join(lines, "\n"), false
			}
			if _, err := exec.LookPath("tesseract"); err != nil {
				return "install rapidocr-onnxruntime (pip) or tesseract-ocr for --find", true
			}
			raw, err := exec.Command("tesseract", tmp, "stdout", "tsv").Output()
			if err != nil {
				return "tesseract failed: " + err.Error(), true
			}
			var hits []string
			for _, line := range strings.Split(string(raw), "\n") {
				f := strings.Split(line, "\t")
				if len(f) < 12 || (q != "" && !strings.Contains(strings.ToLower(f[11]), q)) {
					continue
				}
				x, _ := strconv.Atoi(f[6])
				y, _ := strconv.Atoi(f[7])
				w, _ := strconv.Atoi(f[8])
				h, _ := strconv.Atoi(f[9])
				hits = append(hits, fmt.Sprintf("%s @ (%d,%d)", strings.TrimSpace(f[11]), x+w/2, y+h/2))
				if len(hits) >= limit {
					break
				}
			}
			if len(hits) == 0 {
				return "not found", false
			}
			return strings.Join(hits, "\n"), false
		}
		return RunObserveTool(args, runBrowse, runObserve)
	})
}
