package tools

import "strings"

type Runner func([]string) (string, int)
type Handler func(args map[string]any, runBrowse, runObserve Runner) (string, bool)

var (
	Defs     []map[string]any
	Handlers = map[string]Handler{}
)

func Register(def map[string]any, fn Handler) {
	Defs = append(Defs, def)
	Handlers[def["name"].(string)] = fn
}

func ArgStr(args map[string]any, k string) string {
	if v, ok := args[k].(string); ok {
		return strings.TrimSpace(v)
	}
	return ""
}

func ArgStrList(args map[string]any, k string) []string {
	var out []string
	if raw, ok := args[k].([]any); ok {
		for _, item := range raw {
			if s, ok := item.(string); ok {
				out = append(out, s)
			}
		}
	}
	return out
}

func RunObserveTool(args map[string]any, _, runObserve Runner) (string, bool) {
	flag := ArgStr(args, "flag")
	if flag == "" {
		return "missing flag", true
	}
	argv := append([]string{flag}, ArgStrList(args, "args")...)
	out, code := runObserve(argv)
	return out, code != 0
}
