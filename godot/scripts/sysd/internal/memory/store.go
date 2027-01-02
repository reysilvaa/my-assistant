package memory

import (
	"bufio"
	"encoding/json"
	"os"
	"sort"
	"strings"
	"sync"
	"time"
)

type Entry struct {
	Kind      string    `json:"kind"` // fact | lesson | tool_log | dance
	Text      string    `json:"text"`
	Tags      string    `json:"tags,omitempty"`
	Hits      int       `json:"hits,omitempty"`
	Vec       []float32 `json:"vec,omitempty"`
	Timestamp int64     `json:"ts"`
}

// ponytail: append-only JSONL + token-overlap search (zero deps, Go 1.24 safe); swap for SQLite+FTS5 if >50k entries.
type Store struct {
	path string
	mu   sync.Mutex
	rows []Entry
}

func Open(path string) (*Store, error) {
	s := &Store{path: path}
	f, err := os.Open(path)
	if err != nil {
		if os.IsNotExist(err) {
			return s, nil
		}
		return nil, err
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	idx := map[string]int{}
	for sc.Scan() {
		var e Entry
		if json.Unmarshal(sc.Bytes(), &e) == nil && e.Text != "" {
			key := e.Kind + "\x00" + strings.ToLower(e.Text)
			if i, ok := idx[key]; ok {
				s.rows[i] = e
			} else {
				idx[key] = len(s.rows)
				s.rows = append(s.rows, e)
			}
		}
	}
	return s, nil
}

func (s *Store) Delete(text string) (bool, error) {
	low := strings.ToLower(strings.TrimSpace(text))
	if low == "" {
		return false, nil
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	kept := s.rows[:0]
	removed := false
	for _, r := range s.rows {
		if strings.ToLower(strings.TrimSpace(r.Text)) == low {
			removed = true
			continue
		}
		kept = append(kept, r)
	}
	if !removed {
		return false, nil
	}
	s.rows = kept
	var b strings.Builder
	for _, r := range s.rows {
		if raw, err := json.Marshal(r); err == nil {
			b.Write(raw)
			b.WriteByte('\n')
		}
	}
	tmp := s.path + ".tmp"
	if err := os.WriteFile(tmp, []byte(b.String()), 0600); err != nil {
		return false, err
	}
	if err := os.Rename(tmp, s.path); err != nil {
		return false, err
	}
	return true, nil
}

func (s *Store) Save(kind, text, tags string) error {
	text = strings.TrimSpace(text)
	if text == "" {
		return nil
	}
	if kind == "" {
		kind = "fact"
	}
	e := Entry{Kind: kind, Text: text, Tags: tags, Hits: 1, Timestamp: time.Now().Unix()}
	if kind != "dance" {
		e.Vec = EmbedText(text)
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	low := strings.ToLower(text)
	for i := range s.rows {
		if s.rows[i].Kind == kind && strings.ToLower(s.rows[i].Text) == low {
			s.rows[i].Hits++
			s.rows[i].Timestamp = e.Timestamp
			if tags != "" {
				s.rows[i].Tags = tags
			}
			e = s.rows[i]
			goto appendRow
		}
	}
	s.rows = append(s.rows, e)
appendRow:
	b, err := json.Marshal(e)
	if err != nil {
		return err
	}
	f, err := os.OpenFile(s.path, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	defer f.Close()
	_, err = f.Write(append(b, '\n'))
	return err
}

func (s *Store) Search(query string, limit int, kind ...string) []Entry {
	if limit <= 0 {
		limit = 5
	}
	wantKind := ""
	if len(kind) > 0 {
		wantKind = strings.TrimSpace(kind[0])
	}
	q := strings.ToLower(strings.TrimSpace(query))
	toks := strings.Fields(q)
	var qVec []float32
	if len(toks) > 0 && wantKind != "dance" {
		qVec = EmbedText(q)
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	now := time.Now().Unix()
	type scored struct {
		idx   int
		score int
	}
	var out []scored
	for i, r := range s.rows {
		if wantKind != "" && r.Kind != wantKind {
			continue
		}
		ageDays := (now - r.Timestamp) / 86400
		recency := 0
		if ageDays < 7 {
			recency = 4
		} else if ageDays < 30 {
			recency = 2
		}
		if len(toks) == 0 {
			out = append(out, scored{i, 10 + r.Hits + recency})
			continue
		}
		hay := strings.ToLower(r.Text + " " + r.Tags + " " + r.Kind)
		sc := 0
		for _, tok := range toks {
			if strings.Contains(hay, tok) {
				sc++
			}
		}
		if sc > 0 || (len(qVec) > 0 && len(r.Vec) == len(qVec)) {
			sim := 0
			if len(qVec) > 0 && len(r.Vec) == len(qVec) {
				if c := cosine(qVec, r.Vec); c > 0.25 {
					sim = int(c * 30.0)
				}
			}
			if sc > 0 || sim > 0 {
				out = append(out, scored{i, sc*10 + sim + r.Hits + recency})
			}
		}
	}
	sort.SliceStable(out, func(i, j int) bool {
		if out[i].score != out[j].score {
			return out[i].score > out[j].score
		}
		return s.rows[out[i].idx].Timestamp > s.rows[out[j].idx].Timestamp
	})
	if len(out) > limit {
		out = out[:limit]
	}
	res := make([]Entry, len(out))
	for i, it := range out {
		s.rows[it.idx].Hits++
		res[i] = s.rows[it.idx]
	}
	return res
}
