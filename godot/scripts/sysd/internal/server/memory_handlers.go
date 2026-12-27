package server

import (
	"encoding/json"
	"net/http"
	"strings"
	"sync"

	"sysd/internal/memory"
)

type memSaveReq struct {
	Kind string `json:"kind"`
	Text string `json:"text"`
	Tags string `json:"tags"`
}

var (
	memStore *memory.Store
	memOnce  sync.Once
)

func getMemStore() *memory.Store {
	memOnce.Do(func() {
		if s, err := memory.Open(memoryDBPath()); err == nil {
			memStore = s
		}
	})
	return memStore
}

func handleMemorySave(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	if !checkAuth(w, r) {
		return
	}
	var req memSaveReq
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil || strings.TrimSpace(req.Text) == "" {
		http.Error(w, "bad json", http.StatusBadRequest)
		return
	}
	s := getMemStore()
	if s == nil {
		http.Error(w, "memory store unavailable", http.StatusInternalServerError)
		return
	}
	if err := s.Save(req.Kind, req.Text, req.Tags); err != nil {
		http.Error(w, err.Error(), http.StatusInternalServerError)
		return
	}
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write([]byte("ok"))
}

func handleMemorySearch(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	if !checkAuth(w, r) {
		return
	}
	s := getMemStore()
	if s == nil {
		http.Error(w, "memory store unavailable", http.StatusInternalServerError)
		return
	}
	hits := s.Search(r.URL.Query().Get("q"), 8)
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(map[string]any{"hits": hits})
}
