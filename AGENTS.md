# Project Rules: anime-assist

## Godot VRM Avatar Rig & Poses
- **Floor grounding**: Always include `LeftToes`/`RightToes` (fallback to `LeftFoot`/`RightFoot`) when computing lowest foot Y in `avatar.gd` / `avatar_rig.gd`.
- **No ice skating**: Stationary poses (e.g., `dance` in `poses/body.gd`) must NOT translate root `rx`/`rz`; only `peek`, `close`, `selfie`, or explicit `x=`/`z=` overrides may shift root XZ.
- **No pendulum leg swing**: Keep grounded hip-to-leg isolation at `1.0` in `poses/legs.gd` and leg lerp speed `>= 6.0` in `avatar.gd`.

## Sysd Memory Store & HTTP API
- **Storage**: `godot/scripts/sysd/internal/memory/store.go` is append-only JSONL (not SQLite). Deduplicate on `Save` and weight search by token overlap + `Hits` + recency.
- **API contract**: `memory_handlers.go` must return consistent JSON (`application/json`), `201 Created` on save, validate `kind` (`fact|lesson|tool_log`), support `?limit=` & `?kind=` on search, and never leak raw `err.Error()` in `500` responses.
