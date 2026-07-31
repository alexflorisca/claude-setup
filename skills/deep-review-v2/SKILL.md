---
name: deep-review-v2
description: Multi-agent code review that catches real bugs, not style nits. Dispatches 8 parallel specialist finders (bug-hunter, type-and-contract, security, error-handling, architecture, performance, tests-and-regressions, docs), optionally adds a Codex cross-model finder and an independent Codex verifier at effort=high+/ultra, then runs a collaborative verifier that confirms/softens/dismisses each finding. Reviews committed branch changes, uncommitted/staged work, or an open PR. A finder+verifier alternative to the deep-review skill.
user_invocable: true
---

# Deep Review v2

Multi-agent code review for high-signal findings only. A finder+verifier alternative to the `deep-review` skill (which uses three role-based reviewer agents). Does not propose fixes — output goes to chat (or JSON, opt-in).

---

## When to Invoke

- User runs `/deep-review-v2` (current branch), `/deep-review-v2 mode=working` (uncommitted work), or `/deep-review-v2 pr=123`
- An agent needs a thorough review before declaring work complete or shipping
- A fix-loop (e.g. an auto-fix wrapper) needs machine-readable findings via `format=json`

## Arguments

| Arg | Default | Meaning |
|---|---|---|
| `target=<branch>` | autodetect (`main` → `master` → `develop`) | Branch to diff against. Used by `mode=branch`/`mode=all`. |
| `mode=branch\|working\|staged\|all` | `branch` | What to review — see modes below. Ignored in PR mode. |
| `pr=<number>` | (unset) | Review a specific open PR. Fetches diff via `gh` (fallback: GitHub MCP). |
| `effort=low\|medium\|high\|ultra` | `medium` | Scales finder set, Codex use, and verifier rigor. |
| `format=markdown\|json` | `markdown` | `json` emits a machine-readable findings array instead of a chat report. |
| `repo=<owner/name>` | inferred from `git remote` | Only used for PR mode. |

### Modes

| Mode | Diff reviewed |
|---|---|
| `branch` *(default)* | Committed changes on this branch vs merge-base (`REF...HEAD`). |
| `working` | All uncommitted changes (staged + unstaged) vs `HEAD`. |
| `staged` | Staged changes only. |
| `all` | Everything different from base, including uncommitted (`REF`). |

### Effort

| Effort | Finders | Codex finder | Verifier |
|---|---|---|---|
| `low` | bug-hunter, type-and-contract, security | no | 1 pass |
| `medium` *(default)* | All 8 specialists | no | 1 pass |
| `high` | All 8 specialists | yes if available | 1 pass |
| `ultra` | All 8 specialists | yes if available | 2 passes; **cross-model reconciliation** with Codex if available, else same-model adversarial pass |

If Codex is requested but `codex` is not on PATH, log `codex unavailable, proceeding without cross-model` and continue. **The review must complete successfully without Codex.**

---

## You Are the Orchestrator

You dispatch subagents in parallel. You do NOT edit code, propose fixes, or paste finder reports into your context. Your only output is the synthesized report at the end.

```
        ┌──── bug-hunter ───────┐
        ├──── type-and-contract ┤
prepare ├──── security ─────────┤   verifier      final
context ┤──── error-handling ───├─► (+ Codex      report
bundle  ├──── architecture ─────┤   reconcile     to user
        ├──── performance ──────┤   at ultra)
        ├──── tests/regressions ┤
        ├──── docs ─────────────┤
        └──── codex (high+) ────┘
```

---

## Phase 1 — Prepare context bundle

### 1a. Branch / working / staged modes (no `pr=`)

```bash
~/.claude/skills/deep-review-v2/scripts/prepare-context.sh ${target:-auto} ${mode:-branch}
```

Capture these from the script's last output lines: `DR_DIR`, `DR_TARGET`, `DR_REPO_ROOT`, `DR_MODE`, `DR_STATS`.

### 1b. PR mode (`pr=<number>`)

1. Determine `owner/repo` from `repo=` or `git remote get-url origin`.
2. Fetch the diff: prefer `gh pr diff <number> --patch`; fall back to GitHub MCP (`pull_request_read` + `get_pull_request_files`). Record the PR base ref as `DR_TARGET`.
3. `DR_REPO_ROOT="$(git rev-parse --show-toplevel)"`.
4. Create `/tmp/deep-review-$(uuidgen | tr -d - | head -c 8)/`. Write the unified diff to `diff.patch`, the file list to `files.txt`, and any in-repo `CLAUDE.md`/`REVIEW.md` to `context.md`. Compute `DR_STATS` (file count, changed-line count) from the diff.

### 1c. Sanity + size check

- If `diff.patch` is empty → report "No changes for `$DR_MODE` against `$DR_TARGET`. Nothing to review." and stop.
- Read `DR_STATS`. Let `files` and `lines` be the counts.
  - **Single pass** if `files <= 25` AND `lines <= 1500`. Proceed to Phase 2 over the whole diff.
  - **Batched** otherwise — see Phase 2b.
  - If `lines > 40000` (enormous), report the size and ask the user whether to proceed before spending tokens.

---

## Phase 2 — Dispatch finders in parallel

### Build the SHARED KIT (prepended to every finder prompt)

```
SHARED KIT
- DR_DIR: ${DR_DIR}
- REPO_ROOT: ${DR_REPO_ROOT}   (absolute — cd here first)
- MODE: ${DR_MODE}
- FORMAT: ${format:-markdown}
- TARGET: ${DR_TARGET}
- DIFF: ${DR_DIR}/diff.patch
- CHANGED_FILES: ${DR_DIR}/files.txt
- REPO_CONTEXT: ${DR_DIR}/context.md   (CLAUDE.md, REVIEW.md if present)
[BATCH line only in batched mode: - BATCH: review ONLY these files: <comma-separated list>]
```

### Assemble each finder prompt

For each finder in the effort tier, the prompt is the concatenation, in order, of:

1. The **SHARED KIT** block above.
2. The shared contract: `~/.claude/skills/deep-review-v2/prompts/_common.md`.
3. The lens prompt: `~/.claude/skills/deep-review-v2/prompts/<lens>.md`.

Read `_common.md` and each lens file once at orchestrator start. Dispatch with `Agent`, `subagent_type: "general-purpose"`. **Call Agent for all finders in a single message so they run in parallel.**

| Finder | Lens file |
|---|---|
| bug-hunter | `prompts/bug-hunter.md` |
| type-and-contract | `prompts/type-and-contract.md` |
| security | `prompts/security.md` |
| error-handling | `prompts/error-handling.md` |
| architecture | `prompts/architecture.md` |
| performance | `prompts/performance.md` |
| tests-and-regressions | `prompts/tests-and-regressions.md` |
| docs | `prompts/docs.md` |

Each finder **writes its own** `${DR_DIR}/findings-<slug>.md` and returns a one-line status. **Do not** collect their report bodies — only their status lines. The verifier reads the files off disk.

### Codex finder (effort high/ultra only)

1. `command -v codex` — skip + log if missing.
2. Else run the recipe in `prompts/codex.md` (honors `FORMAT`), writing `${DR_DIR}/findings-codex.md`.

### Phase 2b — Batched dispatch (large diffs)

When 1c selected batching:
1. Partition the changed files (from `files.txt`) into groups by top-level directory, each group ≤ ~600 changed lines (split a hot directory further if needed).
2. For each batch, run the full finder fan-out with a `BATCH:` line in the SHARED KIT listing that batch's files. Finders write `${DR_DIR}/findings-<slug>-batch<k>.md`.
3. Run batches sequentially (or a couple concurrently if small) to respect context limits.
4. The verifier (Phase 3) reads **all** `findings-*` files across batches and dedupes globally.
5. Tell the user how many batches ran and how files were grouped.

---

## Phase 3 — Verifier

Once all finders have written their files, dispatch **one** verifier `Agent` (`subagent_type: "general-purpose"`).

Prompt = SHARED KIT block + `~/.claude/skills/deep-review-v2/prompts/verifier.md`. Instruct it to read every `${DR_DIR}/findings-*.md` and `${DR_DIR}/files.txt`.

The verifier:
- Reads every finder file and the actual code at each cited line.
- Marks each finding `confirmed`, `concern`, or `false_positive`.
- Deduplicates findings naming the same root cause.
- Builds a **coverage ledger**: confirms every changed file in `files.txt` was examined; flags any file no finder addressed.
- Ranks by severity and returns the report (markdown, or JSON if `FORMAT=json`).

### Ultra: cross-model reconciliation

For `effort=ultra`, after the first verifier pass (which must emit stable finding IDs `F1, F2, …`):

- **If Codex is available:** run `prompts/codex-verifier.md` over the diff + the pass-1 candidate findings. It returns a verdict per ID (`agree | disagree | uncertain` + reason). Then run a **second** verifier pass with those verdicts attached, applying: a finding stays `confirmed` only if Codex did not `disagree`; a Codex `disagree` downgrades it to `⚠️ Concern` (surface the disagreement and Codex's reason — never silently drop). Codex-only concerns Claude rejected stay rejected.
- **If Codex is unavailable:** run the second verifier pass in same-model adversarial framing (verifier's `## Ultra mode`).

---

## Phase 4 — Output

**`format=markdown` (default):** display the verifier's report directly in chat. Do **not** write it to a repo file. Shape:

```
# Deep review — <branch | working | PR #N>   (mode: <mode>)

## Summary
🔴 <N> Important · 🟡 <N> Nit · 🟣 <N> Pre-existing · ⚠️ <N> Concern
[If zero Important and zero Concern → "No blocking findings."]

## 🔴 Important
### <file>:<line> — <one-line claim>
**Failure mode:** <concrete input → wrong observable behaviour>
**Evidence:** <file:line refs>
**Found by:** <finder name(s)>

## ⚠️ Concern
### <file>:<line> — <one-line claim>
**Why this is worth raising:** <reasoning>
**What would confirm it:** <test or check>
**Found by:** <finder name(s)>   [Codex: disagree — <reason>, if applicable]

## 🟡 Nit     (cap 5; overflow → "+N similar items not shown")
## 🟣 Pre-existing
## Coverage   <files examined> / <files changed>; <list any unreviewed files>
## Skipped    <count> dismissed as false positives (no detail)
```

**`format=json`:** print one fenced ```json block containing the verifier's array. Each element: `{id, lens[], severity, confidence, file, line, claim, failure_mode, evidence[], why, status}` where `status ∈ confirmed|concern`. Append a `_meta` object with `{mode, target, files_changed, files_examined, skipped_false_positives}`. Nothing else outside the block — a wrapper parses it.

After output, clean up:

```bash
rm -rf "$DR_DIR"
```

---

## What this skill never does

- Edit code, propose patches, or apply fixes.
- Post inline GitHub comments.
- Write a findings file into the repo or anywhere persistent (the `/tmp` bundle is deleted).
- Block merge or fail a check run.
- Re-run on its own.

## Iron rules

1. Finders run **in parallel** (one message, multiple Agent calls). Never sequential.
2. Every finding cites `file:line`. The verifier drops findings that don't.
3. **No style, formatting, or naming findings — ever.**
4. The verifier triages honestly, not adversarially-by-default: a sound but unproven finding becomes `⚠️ Concern`, not a `false_positive`.
5. Pass the **absolute `REPO_ROOT`** to every subagent and the verifier — they don't inherit cwd.
6. Finders **self-write** their findings file and return only a status line. The orchestrator never holds report bodies.
7. Per-finder cap 5 findings; cap 5 nits in the final report.
8. Output goes to chat or one JSON block — never a persistent file.
