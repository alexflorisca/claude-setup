#!/bin/bash
#
# Codex Interactive Review Loop
#
# Maintains a persistent Codex session for iterative code review.
# Use this when you need multiple review rounds with fixes in between.
#
# Usage:
#   ./review-loop.sh [options] [prompt]
#
# Options:
#   --start           Start a new review session (default)
#   --resume          Resume the last session
#   --session <id>    Resume a specific session ID
#   --staged          Review staged git changes (default)
#   --unstaged        Review all uncommitted changes
#   --files <files>   Review specific files (comma-separated)
#   --dir <path>      Review entire directory
#   --security        Focus on security audit
#   --performance     Focus on performance review
#   --model <model>   Use specific model (e.g., o3)
#   --list            List available sessions
#   --help            Show this help message
#
# Examples:
#   # Start a new review session
#   ./review-loop.sh --start "Review src/websocket/ for thread safety"
#
#   # Resume last session with follow-up
#   ./review-loop.sh --resume "I fixed the race conditions. Please verify."
#
#   # Resume specific session
#   ./review-loop.sh --session abc123 "Any remaining issues?"
#
#   # List available sessions
#   ./review-loop.sh --list

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Default values
MODE="start"
REVIEW_TYPE="staged"
MODEL=""
BRANCH="main"
FILES=""
DIR=""
FOCUS=""
SESSION_FILE="${TMPDIR:-/tmp}/codex_review_session.txt"
PROMPT=""

print_help() {
    head -50 "$0" | tail -48 | sed 's/^# //' | sed 's/^#//'
}

log_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $1" >&2
}

log_warning() {
    echo -e "${YELLOW}[WARN]${NC} $1"
}

log_session() {
    echo -e "${CYAN}[SESSION]${NC} $1"
}

check_codex() {
    if ! command -v codex &> /dev/null; then
        log_error "Codex CLI is not installed."
        echo "Install with: npm install -g @openai/codex"
        echo "Or: brew install --cask codex"
        exit 1
    fi
}

# Save session ID for later resumption
save_session() {
    local session_id="$1"
    echo "$session_id" > "$SESSION_FILE"
    log_success "Session ID saved to: $SESSION_FILE"
}

# Get last session ID from file
get_last_session() {
    if [[ -f "$SESSION_FILE" ]]; then
        cat "$SESSION_FILE"
    else
        log_error "No previous session found. Use --start to begin a new review."
        exit 1
    fi
}

# List available Codex sessions
list_sessions() {
    log_info "Available Codex sessions:"
    echo ""

    if [[ -d "$HOME/.codex/sessions" ]]; then
        # List sessions with timestamps
        find "$HOME/.codex/sessions" -type f -name "*.json" 2>/dev/null | while read -r session_file; do
            local session_id=$(basename "$session_file" .json)
            local modified=$(stat -f "%Sm" -t "%Y-%m-%d %H:%M" "$session_file" 2>/dev/null || stat -c "%y" "$session_file" 2>/dev/null | cut -d'.' -f1)
            echo "  $session_id  ($modified)"
        done | sort -k2 -r
    else
        log_warning "No sessions directory found at ~/.codex/sessions/"
    fi

    echo ""
    if [[ -f "$SESSION_FILE" ]]; then
        local last_session=$(cat "$SESSION_FILE")
        log_session "Last used session in this project: $last_session"
    fi
}

# Build the review prompt
build_prompt() {
    local user_prompt="$1"
    local base_prompt=""
    local focus_prompt=""

    # Focus-specific additions
    if [[ "$FOCUS" == "security" ]]; then
        focus_prompt="Focus on security issues:
- SQL injection, XSS, command injection
- Authentication/authorization flaws
- Sensitive data exposure
- Input validation issues

Rate severity: Critical / High / Medium / Low"
    elif [[ "$FOCUS" == "performance" ]]; then
        focus_prompt="Focus on performance issues:
- Algorithm complexity (O(n^2) or worse)
- Memory leaks, unnecessary allocations
- N+1 queries, blocking operations
- Missing caching opportunities

Provide specific optimization suggestions."
    else
        focus_prompt="Provide a comprehensive review:
1. Code correctness and logic errors
2. Security vulnerabilities
3. Performance concerns
4. Code quality and maintainability
5. Error handling completeness

Rate findings: Critical / High / Medium / Low"
    fi

    # Build prompt based on review type
    case $REVIEW_TYPE in
        staged)
            base_prompt="Review staged git changes (git diff --cached).

$focus_prompt"
            ;;
        unstaged)
            base_prompt="Review uncommitted changes (git diff HEAD).

$focus_prompt"
            ;;
        files)
            base_prompt="Review these files: $FILES

$focus_prompt"
            ;;
        dir)
            base_prompt="Review code in: $DIR

$focus_prompt"
            ;;
    esac

    # Add user's custom prompt
    if [[ -n "$user_prompt" ]]; then
        echo "$base_prompt

$user_prompt"
    else
        echo "$base_prompt"
    fi
}

# Run Codex with session management
run_codex() {
    local mode="$1"
    local prompt="$2"

    # --full-auto (and any other top-level flag) must come AFTER the `exec` subcommand —
    # `codex --full-auto exec ...` errors with "unexpected argument" on current codex.
    local cmd="codex exec --full-auto"
    [[ -n "$MODEL" ]] && cmd="$cmd --model $MODEL"

    case $mode in
        start)
            log_info "Starting new review session..."
            cmd="$cmd --json"
            ;;
        resume)
            local session_id="$3"
            log_info "Resuming session: $session_id"
            cmd="$cmd resume $session_id"
            ;;
    esac

    echo ""
    log_info "Prompt: $prompt"
    echo ""

    # For start mode, capture session ID from JSON output
    if [[ "$mode" == "start" ]]; then
        local output_file="${TMPDIR:-/tmp}/codex_review_$$.json"
        eval "$cmd" "\"$prompt\"" 2>/dev/null | tee "$output_file" | jq -r 'select(.type == "item.completed") | .item.content' 2>/dev/null || eval "$cmd" "\"$prompt\""

        # Try to extract session ID
        local session_id=$(jq -r 'select(.type == "thread.started") | .thread.id' "$output_file" 2>/dev/null)
        if [[ -n "$session_id" && "$session_id" != "null" ]]; then
            save_session "$session_id"
        fi
        rm -f "$output_file"
    else
        # Resume mode - just run directly
        eval "$cmd" "\"$prompt\""
    fi

    echo ""
    log_success "Review complete!"
    echo ""
    log_info "Continue the conversation with:"
    echo "  $0 --resume \"your follow-up question\""
    echo ""
}

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --start)
            MODE="start"
            shift
            ;;
        --resume)
            MODE="resume"
            shift
            ;;
        --session)
            MODE="resume"
            SESSION_ID="$2"
            shift 2
            ;;
        --list)
            check_codex
            list_sessions
            exit 0
            ;;
        --staged)
            REVIEW_TYPE="staged"
            shift
            ;;
        --unstaged)
            REVIEW_TYPE="unstaged"
            shift
            ;;
        --files)
            REVIEW_TYPE="files"
            FILES="$2"
            shift 2
            ;;
        --dir)
            REVIEW_TYPE="dir"
            DIR="$2"
            shift 2
            ;;
        --security)
            FOCUS="security"
            shift
            ;;
        --performance)
            FOCUS="performance"
            shift
            ;;
        --model)
            MODEL="$2"
            shift 2
            ;;
        --help|-h)
            print_help
            exit 0
            ;;
        *)
            # Treat as prompt
            PROMPT="$*"
            break
            ;;
    esac
done

check_codex

# Execute based on mode
case $MODE in
    start)
        PROMPT=$(build_prompt "$PROMPT")
        run_codex start "$PROMPT"
        ;;
    resume)
        if [[ -z "$SESSION_ID" ]]; then
            SESSION_ID=$(get_last_session)
        fi
        run_codex resume "$PROMPT" "$SESSION_ID"
        ;;
esac
