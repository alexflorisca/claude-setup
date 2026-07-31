# Codex Cross-Model Finder (effort=high+)

Send the diff to OpenAI Codex CLI for a second-opinion review from a different model. This is the orchestrator's recipe — there is no subagent dispatch here.

## Preconditions

1. `effort` is `high` or `ultra`.
2. `command -v codex` succeeds. If not, log "codex unavailable, proceeding without cross-model" and skip.

## Invocation

```bash
codex exec \
  -m gpt-5.3-codex \
  -s read-only \
  -o "${DR_DIR}/findings-codex.md" \
  "$(cat <<EOF
You are reviewing a code diff for real bugs. The diff is in ${DR_DIR}/diff.patch.
Repo context (CLAUDE.md, REVIEW.md, etc.) is in ${DR_DIR}/context.md.
Working directory is the repository root; you may read files but not write.

Find:
  - Logic and lifecycle bugs
  - Type / contract violations
  - Security defects
  - Error-handling holes
  - Architectural regressions (broken cross-module assumptions, layering)
  - Performance regressions with real input scale
  - Test gaps for new branching behaviour
  - Documentation that is now stale or misleading

DO NOT report:
  - Style, formatting, naming
  - "Could be simplified" suggestions
  - Defensive coding without a concrete failure mode
  - Issues the static type checker or linter will already flag

For each finding, output exactly:
  ## Finding N
  **Severity:** important | nit | pre_existing
  **Confidence:** high | medium | low
  **File:line:** path:N
  **Claim:** one sentence
  **Failure mode:** concrete input → wrong observable behaviour
  **Evidence:** file:line citations
  **Why this matters:** one line

Cap at 7 findings, ranked by importance. If you find nothing, output exactly:
  # codex
  No findings.

Otherwise prefix your report with the line: # codex

If the SHARED KIT sets FORMAT=json, instead output ONLY a JSON array matching
the finder schema in _common.md (objects with lens="codex", severity,
confidence, file, line, claim, failure_mode, evidence[], why). Empty -> [].
EOF
)"
```

## Notes

- `-s read-only` is mandatory. Codex must not modify the working tree.
- `-o` writes to the canonical findings file the verifier reads.
- If codex returns non-zero or the output file is empty, write a stub:
  ```
  # codex
  Codex finder failed (exit code N) — proceeding without cross-model input.
  ```
- Do not retry codex on failure. The verifier will still run on the remaining finders' output.

## Why include codex

Codex's GPT-5.3-codex has decorrelated blind spots from Claude. Empirically it catches a non-trivial subset of bugs the Claude-based finders miss (and vice versa). At `high+` effort the marginal cost is acceptable.
