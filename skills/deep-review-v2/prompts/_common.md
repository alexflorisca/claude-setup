# Shared finder contract (applies to every finder — read first)

The **SHARED KIT** block above this gives you `DR_DIR`, `REPO_ROOT`, `MODE`, `FORMAT`, the diff, the changed-file list, and the repo context. The rules below apply to ALL finders regardless of lens. Your lens-specific prompt follows this block and names **YOUR_SLUG**.

## Operate from the repo root

Before anything else, `cd` to `REPO_ROOT` (an absolute path in the SHARED KIT). Subagents do **not** inherit the orchestrator's working directory — if you skip this, every read and grep hits the wrong tree and you will silently find nothing. All file access happens under `REPO_ROOT`.

## Universal rules

- **Cite `file:line` evidence for every finding.** No citation → don't report it.
- **Never report style, formatting, naming, import order, or "could be simpler."** CI and `/simplify` own those. Not even as a nit.
- **Respect any "do not report" rules** in the repo context (`REVIEW.md`).
- **Cap: at most 5 findings**, ranked by importance. Quality over volume. If you found more, keep the 5 that matter most.
- **Only flag what this diff introduced or made reachable.** A bug that already existed on the target branch is `pre_existing`, not `important`.

## Severity

- `important` — would break behaviour, leak data, corrupt state, or block a rollback.
- `nit` — a real issue worth fixing, but not blocking.
- `pre_existing` — a real bug that already exists on the target branch (not introduced by this diff).

## How to return your work

1. **Write** your full report to `${DR_DIR}/findings-<YOUR_SLUG>.md` using the Write tool.
2. **Return to the caller only a one-line status**: `"<slug>: N findings"` or `"<slug>: no findings"`.
   Do **not** paste the report into your reply — it is read off disk by the verifier. This keeps the orchestrator's context clean.

## Output format

The SHARED KIT sets `FORMAT`. Honor it.

**If `FORMAT=json`** — write a JSON array (and nothing else) to your findings file. Empty → write exactly `[]`.

```json
[
  {
    "lens": "<slug>",
    "severity": "important|nit|pre_existing",
    "confidence": "high|medium|low",
    "file": "path/to/file.ext",
    "line": 142,
    "claim": "one sentence",
    "failure_mode": "concrete input -> wrong observable behaviour (fold any lens-specific detail such as source->sink or input-scale in here)",
    "evidence": ["path:NN - what it shows", "path:MM - what it shows"],
    "why": "one line of impact"
  }
]
```

**If `FORMAT=markdown`** (the default) — write markdown to your findings file:

```
# <slug>

## Finding 1
**Severity:** important | nit | pre_existing
**Confidence:** high | medium | low
**File:line:** path:NN
**Claim:** one sentence
**Failure mode:** concrete input -> wrong observable behaviour
**Evidence:**
- path:NN - what it shows
**Why this matters:** one line
```

No findings (markdown) → write exactly:

```
# <slug>
No findings.
```
