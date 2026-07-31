#!/usr/bin/env bash
#
# usage.sh — Query Claude.ai subscription usage (5-hour session + 7-day weekly).
#
# Reverse-engineered from Claude Code's `fetchUtilization` codepath:
#   GET https://api.anthropic.com/api/oauth/usage
#   Authorization: Bearer <claudeAiOauth.accessToken from macOS Keychain>
#   anthropic-beta: oauth-2025-04-20
#
# Reads the OAuth token from the macOS Keychain (service "Claude Code-credentials").
# Prints a JSON object to stdout. Exits non-zero on failure with an {"error":...} object.
#
# This skill ONLY reports usage. It does not decide anything — the calling agent
# interprets the numbers and acts.
#
# `utilization` is a server-computed percentage (0-100). `remaining = 100 - utilization`.
#
# Output JSON shape:
#   {
#     "ok": true,
#     "subscription": "max",
#     "five_hour":  { "utilization": 8,  "remaining": 92, "resets_at": "..." },
#     "seven_day":  { "utilization": 37, "remaining": 63, "resets_at": "..." },
#     "seven_day_sonnet": { ... } | null,
#     "seven_day_opus":   { ... } | null,
#     "extra_usage": { ... } | null,
#     "raw": { ...verbatim API response... }
#   }

set -euo pipefail

KEYCHAIN_SERVICE="Claude Code-credentials"
ENDPOINT="https://api.anthropic.com/api/oauth/usage"
BETA_HEADER="oauth-2025-04-20"

err() {
  # Emit a structured error and exit non-zero so callers can branch on it.
  printf '{"ok":false,"error":%s}\n' "$(printf '%s' "$1" | jq -R -s '.')"
  exit "${2:-1}"
}

command -v jq   >/dev/null 2>&1 || err "jq is required but not installed (brew install jq)" 3
command -v curl >/dev/null 2>&1 || err "curl is required but not installed" 3

# --- Read credentials from the Keychain -------------------------------------
CRED="$(security find-generic-password -s "$KEYCHAIN_SERVICE" -w 2>/dev/null || true)"
[ -n "$CRED" ] || err "no credentials in Keychain under service '$KEYCHAIN_SERVICE' (are you logged in to Claude Code?)" 4

TOKEN="$(printf '%s' "$CRED" | jq -r '.claudeAiOauth.accessToken // empty')"
[ -n "$TOKEN" ] || err "credentials found but accessToken missing/unparseable" 4

SUBSCRIPTION="$(printf '%s' "$CRED" | jq -r '.claudeAiOauth.subscriptionType // "unknown"')"

# Warn (non-fatally) if the token looks expired; the API call below is the real test.
EXPIRES_AT="$(printf '%s' "$CRED" | jq -r '.claudeAiOauth.expiresAt // empty')"

# --- Call the endpoint ------------------------------------------------------
HTTP_BODY_FILE="$(mktemp)"
trap 'rm -f "$HTTP_BODY_FILE"' EXIT

HTTP_STATUS="$(curl -s -o "$HTTP_BODY_FILE" -w '%{http_code}' \
  --max-time 20 \
  "$ENDPOINT" \
  -H "Authorization: Bearer $TOKEN" \
  -H "anthropic-beta: $BETA_HEADER" \
  -H "Content-Type: application/json" || true)"

BODY="$(cat "$HTTP_BODY_FILE")"

if [ "$HTTP_STATUS" != "200" ]; then
  msg="usage endpoint returned HTTP $HTTP_STATUS"
  if [ "$HTTP_STATUS" = "401" ] || [ "$HTTP_STATUS" = "403" ]; then
    msg="$msg (token rejected — it may have expired; run any 'claude' command to refresh, then retry)"
  fi
  err "$msg: $BODY" 5
fi

# Validate JSON before transforming.
printf '%s' "$BODY" | jq -e . >/dev/null 2>&1 || err "usage endpoint returned non-JSON body: $BODY" 6

# --- Shape the output -------------------------------------------------------
# Add a `remaining` field (100 - utilization) to any present window block.
printf '%s' "$BODY" | jq \
  --arg sub "$SUBSCRIPTION" \
  --arg exp "$EXPIRES_AT" '
    def withRemaining:
      if . == null then null
      else . + { remaining: ((100 - (.utilization // 0)) | . * 100 | round / 100) }
      end;
    {
      ok: true,
      subscription: $sub,
      token_expires_at: ($exp | select(. != "") // null),
      five_hour:         (.five_hour         | withRemaining),
      seven_day:         (.seven_day         | withRemaining),
      seven_day_sonnet:  (.seven_day_sonnet  | withRemaining),
      seven_day_opus:    (.seven_day_opus    | withRemaining),
      extra_usage:       (.extra_usage),
      raw: .
    }'
