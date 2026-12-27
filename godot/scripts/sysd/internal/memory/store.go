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
	Kind      string `json:"kind"` // fact | lesson | tool_log
	Text      string `json:"text"`
	Tags      string `json:"tags,omitempty"`
	Timestamp int64  `json:"ts"`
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
	for sc.Scan() {
		var e Entry
		if json.Unmarshal(sc.Bytes(), &e) == nil && e.Text != "" {
			s.rows = append(s.rows, e)
		}
	}
	return s, nil
}

func (s *Store) Save(kind, text, tags string) error {
	text = strings.TrimSpace(text)
	if text == "" {
		return nil
	}
	if kind == "" {
		kind = "fact"
	}
	e := Entry{Kind: kind, Text: text, Tags: tags, Timestamp: time.Now().Unix()}
	s.mu.Lock()
	defer s.mu.Unlock()
	b, err := json.Marshal(e)
	if err != nil {
		return err
	}
	f, err := os.OpenFile(s.path, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	defer f.Close()
	if _, err := f.Write(append(b, '\n')); err != nil {
		return err
	}
	s.rows = append(s.rows, e)
	return nil
}

func (s *Store) Search(query string, limit int) []Entry {
	if limit <= 0 {
		limit = 5
	}
	q := strings.ToLower(strings.TrimSpace(query))
	toks := strings.Fields(q)
	s.mu.Lock()
	defer s.mu.Unlock()
	type scored struct {
		e     Entry
		score int
	}
	var out []scored
	for _, r := range s.rows {
		if len(toks) == 0 {
			out = append(out, scored{r, 1})
			continue
		}
		hay := strings.ToLower(r.Text + " " + r.Tags + " " + r.Kind)
		sc := 0
		for _, tok := range toks {
			if strings.Contains(hay, tok) {
				sc++
			}
		}
		if sc > 0 {
			out = append(out, scored{r, sc})
		}
	}
	sort.SliceStable(out, func(i, j int) bool {
		if out[i].score != out[j].score {
			return out[i].score > out[j].score
		}
		return out[i].e.Timestamp > out[j].e.Timestamp
	})
	if len(out) > limit {
		out = out[:limit]
	}
	res := make([]Entry, len(out))
	for i, it := range out {
		res[i] = it.e
	}
	return res
}
