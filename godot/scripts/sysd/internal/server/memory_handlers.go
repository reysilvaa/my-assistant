package server

import (
	"encoding/json"
	"net/http"
	"strconv"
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

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func handleMemorySave(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
		return
	}
	if !checkAuth(w, r) {
		return
	}
	var req memSaveReq
	if !decodeJSON(w, r, &req) {
		return
	}
	if strings.TrimSpace(req.Text) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "text is required"})
		return
	}
	if req.Kind != "" && req.Kind != "fact" && req.Kind != "lesson" && req.Kind != "tool_log" && req.Kind != "dance" {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "invalid kind"})
		return
	}
	s := getMemStore()
	if s == nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "memory store unavailable"})
		return
	}
	if err := s.Save(req.Kind, req.Text, req.Tags); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "failed to save memory"})
		return
	}
	writeJSON(w, http.StatusCreated, map[string]any{"ok": true})
}

func handleMemorySearch(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodGet {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
		return
	}
	if !checkAuth(w, r) {
		return
	}
	s := getMemStore()
	if s == nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "memory store unavailable"})
		return
	}
	limit := 8
	if v, err := strconv.Atoi(r.URL.Query().Get("limit")); err == nil && v > 0 {
		if v > 50 {
			v = 50
		}
		limit = v
	}
	hits := s.Search(r.URL.Query().Get("q"), limit, r.URL.Query().Get("kind"))
	writeJSON(w, http.StatusOK, map[string]any{"hits": hits})
}

func handleMemoryDelete(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodDelete && r.Method != http.MethodPost {
		writeJSON(w, http.StatusMethodNotAllowed, map[string]string{"error": "method not allowed"})
		return
	}
	if !checkAuth(w, r) {
		return
	}
	var req struct {
		Text string `json:"text"`
	}
	if !decodeJSON(w, r, &req) {
		return
	}
	if strings.TrimSpace(req.Text) == "" {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": "text is required"})
		return
	}
	s := getMemStore()
	if s == nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "memory store unavailable"})
		return
	}
	deleted, err := s.Delete(req.Text)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": "failed to delete memory"})
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "deleted": deleted})
}
