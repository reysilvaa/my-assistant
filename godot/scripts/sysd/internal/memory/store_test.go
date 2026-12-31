package memory

import (
	"path/filepath"
	"testing"
)

func TestStoreSaveAndSearch(t *testing.T) {
	p := filepath.Join(t.TempDir(), "mem.jsonl")
	s, err := Open(p)
	if err != nil {
		t.Fatal(err)
	}
	if err := s.Save("fact", "User uses Blender 5.3 for VRM avatars", "blender,vrm"); err != nil {
		t.Fatal(err)
	}
	if err := s.Save("lesson", "minimax-m2.7 emits think tags", "llm"); err != nil {
		t.Fatal(err)
	}

	// Reopen to verify persistence
	s2, err := Open(p)
	if err != nil {
		t.Fatal(err)
	}
	hits := s2.Search("blender vrm", 3)
	if len(hits) != 1 || hits[0].Kind != "fact" {
		t.Fatalf("unexpected hits: %+v", hits)
	}
	hits2 := s2.Search("think", 3, "lesson")
	if len(hits2) != 1 || hits2[0].Kind != "lesson" {
		t.Fatalf("unexpected hits2: %+v", hits2)
	}
	// Dedup check
	_ = s2.Save("lesson", "minimax-m2.7 emits think tags", "llm")
	if len(s2.Search("think", 5)) != 1 {
		t.Fatalf("expected deduped entry")
	}
}
