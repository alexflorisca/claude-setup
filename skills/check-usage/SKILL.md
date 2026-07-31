---
name: check-usage
description: Check the user's Claude.ai subscription usage — the rolling 5-hour session limit and the 7-day weekly limit (overall, plus per-model Sonnet/Opus). Use when the user asks how much of their usage/token/quota allowance is left, whether they have headroom for a big task, or when an agent needs to gate expensive work on remaining capacity. Returns the numbers only; the caller decides what to do.
user_invocable: true
---

# Check Usage

Reports the user's Claude.ai subscription usage by calling the same undocumented
endpoint Claude Code's own `/usage` panel uses (`GET /api/oauth/usage`).

This skill **only reports** — it does not decide or act. The agent that invokes it
interprets the numbers (e.g. "weekly remaining < 10% → defer the big task").

## How to run

```bash
~/.claude/skills/check-usage/scripts/usage.sh
```

Prints a JSON object to stdout. Parse it; don't screen-scrape.

## Output

```json
{
  "ok": true,
  "subscription": "max",
  "five_hour":  { "utilization": 10, "remaining": 90, "resets_at": "2026-06-03T12:50:01Z" },
  "seven_day":  { "utilization": 37, "remaining": 63, "resets_at": "2026-06-07T18:00:01Z" },
  "seven_day_sonnet": { "utilization": 22, "remaining": 78, "resets_at": "..." },
  "seven_day_opus":   null,
  "extra_usage": { "is_enabled": true, "monthly_limit": 2000, "used_credits": 0, "currency": "GBP" },
  "raw": { ...verbatim API response... }
}
```

Key fields (each window is a percentage, server-computed):

| Field | Meaning |
|---|---|
| `five_hour` | Rolling 5-hour session window. |
| `seven_day` | **Weekly allowance** — the headline number for "how much is left this week". |
| `seven_day_sonnet` / `seven_day_opus` | Per-model weekly breakdown. `null` when no usage on that model yet. |
| `*.utilization` | Percent **used** (0–100). |
| `*.remaining` | Percent **left** (`100 - utilization`), added by the script for convenience. |
| `*.resets_at` | ISO-8601 UTC timestamp when that window resets. |
| `extra_usage` | Pay-as-you-go overage budget (only relevant once a window hits 100%). |

To query a single window, pipe through jq:

```bash
~/.claude/skills/check-usage/scripts/usage.sh | jq '.seven_day.remaining'   # weekly % left
~/.claude/skills/check-usage/scripts/usage.sh | jq '.five_hour.remaining'   # 5-hour % left
```

## Errors

On failure the script prints `{"ok": false, "error": "..."}` and exits non-zero.
Common cases:

- **Not logged in / no Keychain entry** → exit 4. The user needs to log in to Claude Code.
- **HTTP 401/403** → exit 5. The OAuth token expired; running any `claude` command refreshes it, then retry.
- **`jq`/`curl` missing** → exit 3.

## How it works (for maintainers)

- Reads `claudeAiOauth.accessToken` from the macOS Keychain service `Claude Code-credentials`.
- `GET https://api.anthropic.com/api/oauth/usage` with `Authorization: Bearer <token>`
  and header `anthropic-beta: oauth-2025-04-20`.
- **Undocumented endpoint.** It can change or break on any Claude Code release. If the
  shape changes, re-derive it: `strings <claude binary> | grep -i 'oauth/usage'` and look
  for the `fetchUtilization` codepath. The binary lives at
  `~/.local/share/claude/versions/<version>`.
- macOS only (uses `security`). On Linux the token lives in `~/.claude/.credentials.json`
  instead — swap the `security` call for a `jq` read of that file.
