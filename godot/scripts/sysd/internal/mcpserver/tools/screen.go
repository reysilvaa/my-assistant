package tools

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
)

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
			if len(list) == 0 || strings.TrimSpace(list[0]) == "" {
				return "missing query in args[0]", true
			}
			tmp := filepath.Join(os.TempDir(), "sysd_find.png")
			defer os.Remove(tmp)
			if out, code := runObserve([]string{"--screenshot", tmp}); code != 0 {
				return out, true
			}
			q := strings.ToLower(strings.TrimSpace(list[0]))
			// Prefer RapidOCR (ONNX, PP-OCR) if available; fallback to tesseract.
			py := `import sys
try:
 from rapidocr_onnxruntime import RapidOCR
 res,_ = RapidOCR()(sys.argv[1])
except Exception:
 sys.exit(2)
q = sys.argv[2].lower()
for box, txt, _ in (res or []):
 if q in txt.lower():
  xs = [p[0] for p in box]; ys = [p[1] for p in box]
  print(f"{txt.strip()} @ ({int(sum(xs)/4)},{int(sum(ys)/4)})")`
			pyBin := "python3"
			venvRel := filepath.Join(".local", "share", "pipx", "venvs", "piper-tts", "bin", "python")
			if runtime.GOOS == "windows" {
				pyBin = "python"
				venvRel = filepath.Join(".local", "share", "pipx", "venvs", "piper-tts", "Scripts", "python.exe")
			}
			if home, err := os.UserHomeDir(); err == nil {
				if p := filepath.Join(home, venvRel); func() bool { _, e := os.Stat(p); return e == nil }() {
					pyBin = p
				}
			}
			if out, err := exec.Command(pyBin, "-c", py, tmp, q).Output(); err == nil {
				s := strings.TrimSpace(string(out))
				if s == "" {
					return "not found: " + list[0], false
				}
				lines := strings.Split(s, "\n")
				if len(lines) > 5 {
					lines = lines[:5]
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
				if len(f) < 12 || !strings.Contains(strings.ToLower(f[11]), q) {
					continue
				}
				x, _ := strconv.Atoi(f[6])
				y, _ := strconv.Atoi(f[7])
				w, _ := strconv.Atoi(f[8])
				h, _ := strconv.Atoi(f[9])
				hits = append(hits, fmt.Sprintf("%s @ (%d,%d)", strings.TrimSpace(f[11]), x+w/2, y+h/2))
				if len(hits) >= 5 {
					break
				}
			}
			if len(hits) == 0 {
				return "not found: " + list[0], false
			}
			return strings.Join(hits, "\n"), false
		}
		return RunObserveTool(args, runBrowse, runObserve)
	})
}
