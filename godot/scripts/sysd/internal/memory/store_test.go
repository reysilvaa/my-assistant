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
	// Dedup check + persistence across reopen
	_ = s2.Save("lesson", "minimax-m2.7 emits think tags", "llm")
	s3, err := Open(p)
	if err != nil {
		t.Fatal(err)
	}
	got := s3.Search("think", 5)
	if len(got) != 1 || got[0].Hits < 2 {
		t.Fatalf("expected persisted deduped entry with hits>=2, got %+v", got)
	}
}
