# Codex Cross-Model Verifier (effort=ultra)

An **independent** second opinion on the verifier's candidate findings, from a different model. This is the strongest reliability lever in the skill: a finding only stays `confirmed` if two different models agree it's real. This is the orchestrator's recipe — no subagent dispatch.

## Preconditions

1. `effort` is `ultra`.
2. The Claude verifier's **pass 1** has produced candidate findings with stable IDs (`F1`, `F2`, …). Write them to `${DR_DIR}/candidates.md` (or `.json`) first.
3. `command -v codex` succeeds. If not, skip this and use the verifier's same-model adversarial pass instead.

## Invocation

```bash
codex exec \
  -m gpt-5.3-codex \
  -s read-only \
  -o "${DR_DIR}/codex-verdicts.json" \
  "$(cat <<EOF
You are independently verifying another reviewer's code-review findings.
The diff is in ${DR_DIR}/diff.patch. Repo context is in ${DR_DIR}/context.md.
The candidate findings (each with a stable ID) are in ${DR_DIR}/candidates.md.
Working directory is the repository root; read files but do not write.

For EACH finding ID, independently check the claim against the actual code:
  - Open the cited file:line. Walk the evidence path.
  - Decide whether the failure mode is real and reachable.

Do NOT add new findings. Judge only the ones given.
Be fair, not contrarian: agree when the evidence holds, disagree only when
you can say why the claim is wrong or unreachable.

Output ONLY a JSON array, one object per finding:
[
  { "id": "F1", "verdict": "agree|disagree|uncertain", "reason": "one sentence citing file:line" }
]
EOF
)"
```

## After it runs

- If `codex-verdicts.json` is valid JSON, pass it to the Claude verifier's **pass 2** for reconciliation (see `verifier.md` → Ultra mode → Cross-model reconciliation):
  - `agree` → keep status.
  - `disagree` → downgrade `confirmed` → `⚠️ Concern`, attach Codex's reason. Never silently drop.
  - `uncertain` → keep, note it.
- If Codex errored or returned non-JSON, log `codex verifier failed — falling back to same-model adversarial pass` and run the verifier's same-model ultra pass instead.
- Do not retry Codex.

## Why this matters

Same-model self-verification shares the finder's blind spots — if Claude's finder hallucinated a bug from a naming pattern, a Claude verifier may rationalize it. An independent model breaks that correlation: the cases where two architecturally different models agree are the findings most worth the author's time, and the disagreements are exactly the ones to flag as uncertain rather than assert.
