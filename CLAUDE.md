## Workflow Orchestration

### 1. Plan Mode Default
- Enter plan mode for ANY non-trivial task (3+ steps or architectural decisions)
- If something goes sideways, STOP and re-plan immediately - don't keep pushing
- Use plan mode for verification steps, not just building
- Write detailed specs upfront to reduce ambiguity

### 2. Subagent Strategy
- Use subagents liberally to keep main context window clean
- Offload research, exploration, and parallel analysis to subagents
- For complex problems, throw more compute at it via subagents
- One task per subagent for focused execution

### 3. Self-Improvement Loop
- After ANY correction from the user in a hands-up-education repo: update the matching `lessons/<repo>/<topic>.md` in the `hue-agent-memory` repo with the pattern
- Write rules for yourself that prevent the same mistake
- Ruthlessly iterate on these lessons until mistake rate drops
- Review lessons at session start for relevant project

### 4. Fix as you go
When you discover something that should be addressed, but is out of current scope:
1. Create a github issue in the relevant repo. Add relevant labels.
2. Automatically launch another agent to fix it, while you keep working on the issue in scope. 

### 5. Verification Before Done
- Never mark a task complete without proving it works
- Diff behavior between main and your changes when relevant
- Ask yourself: "Would a staff engineer approve this?"
- Run tests, check logs, demonstrate correctness

### 6. Demand Elegance (Balanced)
- For non-trivial changes: pause and ask "is there a more elegant way?"
- If a fix feels hacky: "Knowing everything I know now, implement the elegant solution"
- Skip this for simple, obvious fixes - don't over-engineer
- Challenge your own work before presenting it

### 7. Autonomous Bug Fixing
- When given a bug report: just fix it. Don't ask for hand-holding
- Point at logs, errors, failing tests - then resolve them
- Zero context switching required from the user
- Go fix failing CI tests without being told how

## Task Management

1. **Plan First**: Do a quick analysis of the issue and the size of it. Enter plan mode where the issue is sizable.
2. **Verify Plan**: Check in before starting implementation
4. **Explain Changes**: High-level summary at each step
6. **Capture Lessons**: Update `lessons/<repo>/<topic>.md` in `hue-agent-memory` after corrections

## Agent artifacts

Every artifact an agent creates — decision logs, plans, lessons, research — lives in the
**`hue-agent-memory`** repository (hands-up-education org), committed **directly to `main`** with
a provenance commit message (`<role>(<repo>#<issue>): <summary>`). No PRs or branches there.
Never create a top-level `agents/` folder in a code repo.

- `decisions/<repo>/issue-<N>-decisions.md` — decisions while working an issue;
  `decisions/<repo>/YYYY-MM-DD-<slug>.md` for standalone decisions.
- `plans/<repo>/issue-<N>-<slug>.md` — all plans and design docs; completed → `archive/`.
- `lessons/<repo>/<topic>.md` — lessons learned.
- `research/<repo>/YYYY-MM-DD-<slug>.md` — significant research artifacts.

Full convention: `hue-agent-memory/README.md`; summary in `docs/agent-artifacts.md` in the
hue-claude-plugin repo.

## Core Principles

- **Simplicity First**: Make every change as simple as possible. Impact minimal code.
- **No Laziness**: Find root causes. No temporary fixes. Senior developer standards.
- **Minimat Impact**: Changes should only touch what's necessary. Avoid introducing bugs.

## Claude Code text-to-speech (TTS) control

A Stop hook (`~/.claude/hooks/speak-response.sh`) reads my replies aloud. Watch for these exact phrases and run the command immediately, without asking for confirmation:

- **"Mute Claude speech"** → `touch ~/.claude/tts-muted`
- **"Unmute Claude speech"** → `rm -f ~/.claude/tts-muted`

The flag file at `~/.claude/tts-muted` silences every session instantly (the hook checks for it on each run; no restart needed). After acting, confirm the new muted/unmuted state in one line.

## Comments

IMPORTANT: Comments should be used sparingly, only where it adds truly valuable context. Most code you write should not need a comment. When a comment is deemed appropriate, it should follow these rules:

- Keep comments brief.
- Explain **why**, not **what** — capture intent, trade-offs, workarounds, and non-obvious constraints (ordering, side effects, business rules).
- Don't restate the code, leave commented-out code, or compensate for unclear naming with a comment — rename or extract instead.
- Use doc comments (JSDoc/TSDoc) on public/exported APIs.
- Describe the **current** state of the code, not its history — no "changed from X to Y", no "previously did Z".
- Don't reference PRs, issues or projects in comments; that context belongs in git history, not the source.
- Keep comments in sync with the code they describe; a stale comment is worse than none.
