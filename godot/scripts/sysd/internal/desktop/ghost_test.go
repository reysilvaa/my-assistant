//go:build !windows

package desktop

import "testing"

func TestGhostInputValidation(t *testing.T) {
	if _, code := GhostInput(nil); code == 0 {
		t.Fatal("expected error for empty args")
	}
	if _, code := GhostInput([]string{"click", "-5", "10"}); code == 0 {
		t.Fatal("expected error for negative coordinates")
	}
	if _, code := GhostInput([]string{"move", "-1", "10"}); code == 0 {
		t.Fatal("expected error for negative move coordinates")
	}
	if _, code := GhostInput([]string{"type"}); code == 0 {
		t.Fatal("expected error for empty type text")
	}
	if _, code := GhostInput([]string{"scroll", "0"}); code == 0 {
		t.Fatal("expected error for zero scroll delta")
	}
	if _, code := GhostInput([]string{"unknown"}); code == 0 {
		t.Fatal("expected error for unknown action")
	}
}
