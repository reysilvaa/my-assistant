//go:build windows

package desktop

import (
	"fmt"
	"os/exec"
	"strconv"
	"strings"
)

// GhostInput executes OS-level mouse/keyboard actions via PowerShell on Windows.
func GhostInput(args []string) (string, int) {
	if len(args) == 0 {
		return "Usage: --ghost <move x y|click x y [btn]|type text|key combo|scroll delta>", 1
	}
	cmdName := args[0]
	rest := args[1:]

	switch cmdName {
	case "move", "click":
		if len(rest) < 2 {
			return "Usage: --ghost " + cmdName + " <x> <y> [button]", 1
		}
		x, err1 := strconv.Atoi(rest[0])
		y, err2 := strconv.Atoi(rest[1])
		if err1 != nil || err2 != nil || x < 0 || y < 0 {
			return "Invalid coordinates", 1
		}
		btnFlag := "0x0002; Start-Sleep -Milliseconds 30; $ev=0x0004"
		if len(rest) >= 3 && rest[2] == "2" {
			btnFlag = "0x0020; Start-Sleep -Milliseconds 30; $ev=0x0040"
		} else if len(rest) >= 3 && rest[2] == "3" {
			btnFlag = "0x0008; Start-Sleep -Milliseconds 30; $ev=0x0010"
		}
		clickPS := ""
		if cmdName == "click" {
			clickPS = fmt.Sprintf(`; [G]::mouse_event(%s,0,0,0,0); [G]::mouse_event($ev,0,0,0,0)`, btnFlag)
		}
		ps := fmt.Sprintf(`Add-Type -TypeDefinition 'using System.Runtime.InteropServices; public class G { [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y); [DllImport("user32.dll")] public static extern void mouse_event(int f,int x,int y,int d,int e); }'; [G]::SetCursorPos(%d,%d)%s`, x, y, clickPS)
		if err := exec.Command("powershell", "-NoProfile", "-Command", ps).Run(); err != nil {
			return fmt.Sprintf("%s failed: %v", cmdName, err), 1
		}
		return fmt.Sprintf("%s %d,%d", cmdName, x, y), 0

	case "type", "key":
		text := strings.Join(rest, " ")
		if text == "" {
			return "Empty " + cmdName, 1
		}
		if cmdName == "type" {
			var b strings.Builder
			for _, r := range text {
				switch r {
				case '+', '^', '%', '~', '(', ')', '{', '}', '[', ']':
					b.WriteByte('{')
					b.WriteRune(r)
					b.WriteByte('}')
				default:
					b.WriteRune(r)
				}
			}
			text = b.String()
		}
		esc := strings.ReplaceAll(text, "'", "''")
		ps := fmt.Sprintf(`Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.SendKeys]::SendWait('%s')`, esc)
		if err := exec.Command("powershell", "-NoProfile", "-Command", ps).Run(); err != nil {
			return fmt.Sprintf("%s failed: %v", cmdName, err), 1
		}
		return cmdName + " ok", 0

	case "scroll":
		if len(rest) < 1 {
			return "Usage: --ghost scroll <delta>", 1
		}
		delta, err := strconv.Atoi(rest[0])
		if err != nil || delta == 0 {
			return "Invalid scroll delta", 1
		}
		wheel := -delta * 120
		ps := fmt.Sprintf(`Add-Type -TypeDefinition 'using System.Runtime.InteropServices; public class G { [DllImport("user32.dll")] public static extern void mouse_event(int f,int x,int y,int d,int e); }'; [G]::mouse_event(0x0800,0,0,%d,0)`, wheel)
		if err := exec.Command("powershell", "-NoProfile", "-Command", ps).Run(); err != nil {
			return fmt.Sprintf("scroll failed: %v", err), 1
		}
		return fmt.Sprintf("scrolled %d", delta), 0

	default:
		return "Unknown ghost action: " + cmdName, 1
	}
}

// MinimizeWindow minimizes windows matching keyword via PowerShell on Windows.
func MinimizeWindow(kw string) (string, int) {
	q := strings.TrimSpace(kw)
	if q == "" {
		return "Usage: --minimize <window_name>", 1
	}
	esc := strings.ReplaceAll(q, "'", "''")
	ps := fmt.Sprintf(`Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public class W { [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h,int n); }'; $c=0; Get-Process | Where-Object { $_.MainWindowTitle -like '*%s*' -or $_.ProcessName -like '*%s*' } | ForEach-Object { if($_.MainWindowHandle -ne 0){ [W]::ShowWindow($_.MainWindowHandle, 6); $c++ } }; "Minimized $c window(s)"`, esc, esc)
	out, err := exec.Command("powershell", "-NoProfile", "-Command", ps).Output()
	if err != nil {
		return fmt.Sprintf("minimize failed: %v", err), 1
	}
	return strings.TrimSpace(string(out)), 0
}
