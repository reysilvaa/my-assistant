package memory

import (
	"bytes"
	"encoding/json"
	"math"
	"net/http"
	"os"
	"strings"
	"time"
)

const cfEmbedModel = "@cf/baai/bge-m3"

var cfHTTP = &http.Client{Timeout: 4 * time.Second}

type cfEmbedResp struct {
	Success bool `json:"success"`
	Result  struct {
		Data [][]float32 `json:"data"`
	} `json:"result"`
}

// EmbedText returns a Cloudflare Workers AI embedding vector, or nil if unconfigured/unavailable.
func EmbedText(text string) []float32 {
	acct := strings.TrimSpace(os.Getenv("CF_ACCOUNT_ID"))
	tok := strings.TrimSpace(os.Getenv("CF_API_TOKEN"))
	text = strings.TrimSpace(text)
	if acct == "" || tok == "" || text == "" {
		return localTrigramVec(text)
	}
	payload, err := json.Marshal(map[string]any{"text": []string{text}})
	if err != nil {
		return nil
	}
	url := "https://api.cloudflare.com/client/v4/accounts/" + acct + "/ai/run/" + cfEmbedModel
	req, err := http.NewRequest(http.MethodPost, url, bytes.NewReader(payload))
	if err != nil {
		return nil
	}
	req.Header.Set("Authorization", "Bearer "+tok)
	req.Header.Set("Content-Type", "application/json")
	resp, err := cfHTTP.Do(req)
	if err != nil {
		return localTrigramVec(text)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return localTrigramVec(text)
	}
	var out cfEmbedResp
	if json.NewDecoder(resp.Body).Decode(&out) != nil || !out.Success || len(out.Result.Data) == 0 {
		return localTrigramVec(text)
	}
	return out.Result.Data[0]
}

// localTrigramVec builds a 64-dim hashed char-trigram vector for zero-dep local fuzzy/semantic recall.
func localTrigramVec(text string) []float32 {
	s := " " + strings.ToLower(strings.TrimSpace(text)) + " "
	r := []rune(s)
	if len(r) < 3 {
		return nil
	}
	vec := make([]float32, 64)
	for i := 0; i+3 <= len(r); i++ {
		h := uint32(2166136261)
		for j := 0; j < 3; j++ {
			h ^= uint32(r[i+j])
			h *= 16777619
		}
		vec[h&63] += 1.0
	}
	return vec
}

func cosine(a, b []float32) float64 {
	if len(a) == 0 || len(a) != len(b) {
		return 0
	}
	var dot, na, nb float64
	for i := range a {
		fa, fb := float64(a[i]), float64(b[i])
		dot += fa * fb
		na += fa * fa
		nb += fb * fb
	}
	if na == 0 || nb == 0 {
		return 0
	}
	return dot / (math.Sqrt(na) * math.Sqrt(nb))
}
