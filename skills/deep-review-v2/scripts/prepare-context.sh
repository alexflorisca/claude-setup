#!/usr/bin/env bash
# Prepare diff + context bundle for deep-review-v2 (branch / working-tree / staged modes).
#
# Usage: prepare-context.sh <target_branch | auto> [mode]
#   mode = branch (default) | working | staged | all
#     branch  : committed changes on this branch vs merge-base   (REF...HEAD)
#     working : all uncommitted changes (staged + unstaged) vs HEAD
#     staged  : staged changes only
#     all     : everything different from base, incl. uncommitted (REF)
#
# Echoes, as the LAST output lines (parsed by the orchestrator):
#   DR_DIR=...        temp bundle directory
#   DR_TARGET=...     resolved target branch (or "HEAD" for working/staged)
#   DR_REPO_ROOT=...  absolute repo root — pass to every subagent
#   DR_MODE=...       the mode actually used
#   DR_STATS=files=<n>,lines=<n>   change size, for batching decisions

set -euo pipefail

TARGET_ARG="${1:-auto}"
MODE="${2:-branch}"

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

# --- Detect target branch (only needed for branch/all modes) -----------------
detect_target() {
  if [[ "$TARGET_ARG" == "auto" ]]; then
    for candidate in main master develop; do
      if git show-ref --verify --quiet "refs/remotes/origin/${candidate}" \
         || git show-ref --verify --quiet "refs/heads/${candidate}"; then
        echo "$candidate"; return
      fi
    done
    echo "main"
  else
    echo "$TARGET_ARG"
  fi
}

resolve_ref() {
  local target="$1"
  if git show-ref --verify --quiet "refs/remotes/origin/${target}"; then
    echo "origin/${target}"
  elif git show-ref --verify --quiet "refs/heads/${target}"; then
    echo "${target}"
  else
    echo "ERROR: target branch '${target}' not found locally or on origin" >&2
    exit 1
  fi
}

# --- Build the diff spec per mode --------------------------------------------
case "$MODE" in
  branch)
    TARGET="$(detect_target)"
    REF="$(resolve_ref "$TARGET")"
    DIFF_SPEC=("${REF}...HEAD")
    ;;
  all)
    TARGET="$(detect_target)"
    REF="$(resolve_ref "$TARGET")"
    DIFF_SPEC=("${REF}")
    ;;
  working)
    TARGET="HEAD"
    DIFF_SPEC=("HEAD")
    ;;
  staged)
    TARGET="HEAD"
    DIFF_SPEC=("--staged")
    ;;
  *)
    echo "ERROR: unknown mode '${MODE}' (use branch|working|staged|all)" >&2
    exit 1
    ;;
esac

# --- Build temp dir ----------------------------------------------------------
ID="$(uuidgen 2>/dev/null | tr -d - | head -c 8 || date +%s%N | tail -c 8)"
DR_DIR="/tmp/deep-review-${ID}"
mkdir -p "$DR_DIR"

# --- Capture diff ------------------------------------------------------------
# -U20 gives finders 20 lines of surrounding context, not 3 — the single
# biggest quality knob for diff-based review.
git diff -U20 "${DIFF_SPEC[@]}" > "${DR_DIR}/diff.patch" 2>/dev/null || true
git diff --name-status "${DIFF_SPEC[@]}" > "${DR_DIR}/files.txt" 2>/dev/null || true

# --- Change-size stats (for the orchestrator's batching decision) ------------
FILE_COUNT="$(wc -l < "${DR_DIR}/files.txt" 2>/dev/null | tr -d '[:space:]')"
FILE_COUNT="${FILE_COUNT:-0}"
LINE_COUNT="$(git diff --numstat "${DIFF_SPEC[@]}" 2>/dev/null \
  | awk '{ if ($1 != "-") a+=$1; if ($2 != "-") d+=$2 } END { print a+d+0 }')"
LINE_COUNT="${LINE_COUNT:-0}"

# --- Aggregate repo context (CLAUDE.md, REVIEW.md) ---------------------------
{
  echo "# Repository context"
  echo
  echo "## Mode: ${MODE}"
  echo "## Target: ${TARGET}"
  echo "## Repo root: ${REPO_ROOT}"
  echo
  while IFS= read -r f; do
    [[ -z "$f" ]] && continue
    echo "## ---- ${f#"${REPO_ROOT}"/} ----"
    echo
    cat "$f"
    echo
  done < <(find "$REPO_ROOT" \
            -path '*/node_modules' -prune -o \
            -path '*/.git' -prune -o \
            -path '*/dist' -prune -o \
            -path '*/build' -prune -o \
            \( -name 'CLAUDE.md' -o -name 'REVIEW.md' \) -print 2>/dev/null \
          | sort)
} > "${DR_DIR}/context.md"

# --- Output env vars (LAST lines, parsed by orchestrator) --------------------
echo "DR_DIR=${DR_DIR}"
echo "DR_TARGET=${TARGET}"
echo "DR_REPO_ROOT=${REPO_ROOT}"
echo "DR_MODE=${MODE}"
echo "DR_STATS=files=${FILE_COUNT},lines=${LINE_COUNT}"
