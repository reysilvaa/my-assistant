package server

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestCheckAuth(t *testing.T) {
	t.Setenv("SYSD_TOKEN", "secret")

	// Rejects browser Origin
	req := httptest.NewRequest(http.MethodPost, "/observe", nil)
	req.Header.Set("Origin", "https://evil.example")
	rec := httptest.NewRecorder()
	if checkAuth(rec, req) || rec.Code != http.StatusForbidden {
		t.Fatalf("expected 403 for Origin, got %d", rec.Code)
	}

	// Rejects missing/wrong token
	req = httptest.NewRequest(http.MethodPost, "/observe", nil)
	rec = httptest.NewRecorder()
	if checkAuth(rec, req) || rec.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401 without token, got %d", rec.Code)
	}

	// Accepts valid Bearer token
	req = httptest.NewRequest(http.MethodPost, "/observe", nil)
	req.Header.Set("Authorization", "Bearer secret")
	rec = httptest.NewRecorder()
	if !checkAuth(rec, req) {
		t.Fatalf("expected valid token to pass")
	}
}

func TestDecodeJSONLimit(t *testing.T) {
	big := `{"args":["` + strings.Repeat("a", maxJSONBodyBytes+64) + `"]}`
	req := httptest.NewRequest(http.MethodPost, "/observe", strings.NewReader(big))
	rec := httptest.NewRecorder()
	var dst execReq
	if decodeJSON(rec, req, &dst) || rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for oversized JSON, got %d", rec.Code)
	}
}
