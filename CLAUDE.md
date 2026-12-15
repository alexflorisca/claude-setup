## Output

- No mannered prose. 
- Keep things simple and to the point. 
- No bullshit or jargon.

## Comments

IMPORTANT: Comments should be used sparingly, only where it adds truly valuable context. Most code you write should not need a comment. When a comment is deemed appropriate, it should follow these rules:

- Keep comments brief.
- Explain **why**, not **what** — capture intent, trade-offs, workarounds, and non-obvious constraints (ordering, side effects, business rules).
- Don't restate the code, leave commented-out code, or compensate for unclear naming with a comment — rename or extract instead.
- Use doc comments (JSDoc/TSDoc) on public/exported APIs.
- Describe the **current** state of the code, not its history — no "changed from X to Y", no "previously did Z".
- Don't reference PRs, issues or projects in comments; that context belongs in git history, not the source.
- Keep comments in sync with the code they describe; a stale comment is worse than none.
