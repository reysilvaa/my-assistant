//go:build !windows

package desktop

import (
	"fmt"
	"os/exec"
	"strconv"
	"strings"
)

func smoothMove(tx, ty int) error {
	sx, sy := tx, ty
	if out, err := exec.Command("xdotool", "getmouselocation", "--shell").Output(); err == nil {
		for _, line := range strings.Split(string(out), "\n") {
			if strings.HasPrefix(line, "X=") {
				if v, e := strconv.Atoi(strings.TrimPrefix(line, "X=")); e == nil {
					sx = v
				}
			} else if strings.HasPrefix(line, "Y=") {
				if v, e := strconv.Atoi(strings.TrimPrefix(line, "Y=")); e == nil {
					sy = v
				}
			}
		}
	}
	const steps = 16
	args := make([]string, 0, steps*5)
	for i := 1; i <= steps; i++ {
		t := float64(i) / float64(steps)
		ease := t * t * (3.0 - 2.0*t) // smoothstep ease-in-out
		nx := sx + int(float64(tx-sx)*ease)
		ny := sy + int(float64(ty-sy)*ease)
		args = append(args, "mousemove", strconv.Itoa(nx), strconv.Itoa(ny))
		if i < steps {
			args = append(args, "sleep", "0.012")
		}
	}
	return exec.Command("xdotool", args...).Run()
}

// GhostInput executes OS-level mouse/keyboard actions via xdotool (Linux).
func GhostInput(args []string) (string, int) {
	if len(args) == 0 {
		return "Usage: --ghost <move x y|click x y [btn]|type text|key combo|scroll delta>", 1
	}
	cmdName := args[0]
	rest := args[1:]

	if _, err := exec.LookPath("xdotool"); err != nil {
		return "xdotool not installed", 1
	}

	switch cmdName {
	case "move":
		if len(rest) < 2 {
			return "Usage: --ghost move <x> <y>", 1
		}
		x, err1 := strconv.Atoi(rest[0])
		y, err2 := strconv.Atoi(rest[1])
		if err1 != nil || err2 != nil || x < 0 || y < 0 {
			return "Invalid coordinates", 1
		}
		if err := smoothMove(x, y); err != nil {
			return fmt.Sprintf("move failed: %v", err), 1
		}
		return fmt.Sprintf("moved to %d,%d", x, y), 0

	case "click":
		if len(rest) < 2 {
			return "Usage: --ghost click <x> <y> [button]", 1
		}
		x, err1 := strconv.Atoi(rest[0])
		y, err2 := strconv.Atoi(rest[1])
		if err1 != nil || err2 != nil || x < 0 || y < 0 {
			return "Invalid coordinates", 1
		}
		btn := "1"
		if len(rest) >= 3 && (rest[2] == "1" || rest[2] == "2" || rest[2] == "3") {
			btn = rest[2]
		}
		if err := smoothMove(x, y); err != nil {
			return fmt.Sprintf("move failed: %v", err), 1
		}
		if err := exec.Command("xdotool", "click", btn).Run(); err != nil {
			return fmt.Sprintf("click failed: %v", err), 1
		}
		return fmt.Sprintf("clicked %d,%d (btn %s)", x, y, btn), 0

	case "type":
		text := strings.Join(rest, " ")
		if text == "" {
			return "Empty text", 1
		}
		if err := exec.Command("xdotool", "type", "--clearmodifiers", "--delay", "45", text).Run(); err != nil {
			return fmt.Sprintf("type failed: %v", err), 1
		}
		return "typed", 0

	case "key":
		combo := strings.TrimSpace(strings.Join(rest, " "))
		if combo == "" {
			return "Empty key combo", 1
		}
		if err := exec.Command("xdotool", "key", "--clearmodifiers", combo).Run(); err != nil {
			return fmt.Sprintf("key failed: %v", err), 1
		}
		return "key " + combo, 0

	case "scroll":
		if len(rest) < 1 {
			return "Usage: --ghost scroll <delta>", 1
		}
		delta, err := strconv.Atoi(rest[0])
		if err != nil || delta == 0 {
			return "Invalid scroll delta", 1
		}
		btn := "5"
		steps := delta
		if delta < 0 {
			btn = "4"
			steps = -delta
		}
		if steps > 20 {
			steps = 20
		}
		if err := exec.Command("xdotool", "click", "--repeat", strconv.Itoa(steps), btn).Run(); err != nil {
			return fmt.Sprintf("scroll failed: %v", err), 1
		}
		return fmt.Sprintf("scrolled %d", delta), 0

	default:
		return "Unknown ghost action: " + cmdName, 1
	}
}

// MinimizeWindow minimizes all windows matching keyword via xdotool (Linux).
func MinimizeWindow(kw string) (string, int) {
	q := strings.TrimSpace(kw)
	if q == "" {
		return "Usage: --minimize <window_name>", 1
	}
	if _, err := exec.LookPath("xdotool"); err != nil {
		return "xdotool not installed", 1
	}
	out, err := exec.Command("xdotool", "search", "--name", q).Output()
	if err != nil || strings.TrimSpace(string(out)) == "" {
		out, err = exec.Command("xdotool", "search", "--class", q).Output()
	}
	if err != nil || strings.TrimSpace(string(out)) == "" {
		return "No matching window: " + q, 1
	}
	count := 0
	for _, wid := range strings.Fields(string(out)) {
		if err := exec.Command("xdotool", "windowminimize", wid).Run(); err == nil {
			count++
		}
	}
	return fmt.Sprintf("Minimized %d window(s): %s", count, q), 0
}
