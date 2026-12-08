#!/usr/bin/env bash
# PreToolUse (Bash) — Conventional Commits, checked before the commit exists rather than after.
#
# The release changelog is generated from these messages, so a malformed subject is not a style
# nit: it is a change that silently vanishes from the release notes.
#
# Policy from .groundwork.yaml:
#   off      - do nothing
#   warn     - allow, and explain what is wrong (default)
#   enforce  - block (exit 2) with the reason on stderr
#
# Inspects the first -m / -am / --message of a `git commit`: quoted, multi-line, or the
# "$(cat <<'EOF' … )" form Claude Code writes by default. Later -m flags are body paragraphs.
# Anything it cannot parse confidently (a variable, -F, an editor), it lets through: a false
# block is far more expensive than a missed lint.

set -uo pipefail
export LC_ALL=C
# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh" 2>/dev/null || exit 0

PAYLOAD="$(cat 2>/dev/null || true)"
CMD="$(gw_field '.tool_input.command' "$PAYLOAD")"
[ -n "$CMD" ] || exit 0

case "$CMD" in
  *"git commit"*) ;;
  *) exit 0 ;;
esac

CWD="$(gw_field '.cwd' "$PAYLOAD")"
[ -n "$CWD" ] || CWD="$PWD"
cd "$CWD" 2>/dev/null || exit 0

GW_CONFIG_FILE="$(gw_find_config "$CWD" 2>/dev/null || true)"
export GW_CONFIG_FILE
[ -f "$GW_CONFIG_FILE" ] || exit 0

POLICY="$(gw_config 'conventional_commits' 'warn')"
[ "$POLICY" = "off" ] && exit 0

# Special characters live in variables: bash 3.2, the macOS default, parses them differently
# when they are written inline inside an expansion.
NL=$'\n'
WS=$' \t\n'
BLANK=$' \t'
END=$' \t\n;&|)'
BS='\'
DQ='"'
SQ="'"
DOLLAR='$'
TICK='`'

# Print the subject line of the first message flag in the arguments that follow `git commit`.
# Prints nothing when there is no message, or none that can be read without running the shell.
gw_subject() {
  local rest="$1" msg="" line delim quoted
  local flag='^(-[a-ln-zA-Z]*m|--message)(=|['"$WS"']*)'
  local word='^([^]['"$WS"'"'"'"'`$;&|()\\]|[][]|"[^"]*"|'"'[^']*'"')+'
  local heredoc='^"?\$\(cat[ ]*<<-?[ ]*(["'"'"'\\]?)([A-Za-z_][A-Za-z0-9_]*)["'"'"']?[ ]*'"$NL"

  # Walk the arguments up to the first message flag.
  while :; do
    rest="${rest#"${rest%%[!$BLANK]*}"}"
    case "$rest" in "$BS$NL"*) rest="${rest#??}"; continue ;; esac
    if [[ "$rest" =~ $flag ]]; then rest="${rest:${#BASH_REMATCH[0]}}"; break; fi
    [[ "$rest" =~ $word ]] || return 0
    rest="${rest:${#BASH_REMATCH[0]}}"
  done

  if [[ "$rest" =~ $heredoc ]]; then
    quoted="${BASH_REMATCH[1]}"
    delim="${BASH_REMATCH[2]}"
    rest="${rest:${#BASH_REMATCH[0]}}"
    # Git drops leading blank lines, so the subject is the first line with anything on it.
    while IFS= read -r line; do
      line="${line#"${line%%[!$BLANK]*}"}"
      [ "$line" = "$delim" ] && return 0
      [ -n "$line" ] && { msg="$line"; break; }
    done <<< "$rest"
    # With a quoted delimiter the text is literal; otherwise $ and ` are the shell's to resolve.
    if [ -z "$quoted" ]; then
      case "$msg" in *"$DOLLAR"*|*"$TICK"*) return 0 ;; esac
    fi
    printf '%s' "$msg"
    return 0
  fi

  case "$rest" in
    \"*)
      rest="${rest#\"}"
      while [ "${rest#"$NL"}" != "$rest" ]; do rest="${rest#"$NL"}"; done
      local dq='^([^"\\'"$NL"']|\\[^'"$NL"'])*'
      [[ "$rest" =~ $dq ]] && msg="${BASH_REMATCH[0]}"
      rest="${rest:${#msg}}"
      # Expansions are only known to the shell. Escaped ones are literal text.
      line=${msg//"$BS$DOLLAR"/}
      line=${line//"$BS$TICK"/}
      case "$line" in *"$DOLLAR"*|*"$TICK"*) return 0 ;; esac
      msg=${msg//"$BS$DQ"/$DQ}
      msg=${msg//"$BS$DOLLAR"/$DOLLAR}
      msg=${msg//"$BS$TICK"/$TICK}
      rest="${rest#\"}"
      ;;
    \'*)
      rest="${rest#\'}"
      while [ "${rest#"$NL"}" != "$rest" ]; do rest="${rest#"$NL"}"; done
      while :; do
        line="${rest%%[$SQ$NL]*}"
        msg="$msg$line"
        rest="${rest:${#line}}"
        # '\'' is how a single-quoted string spells an apostrophe.
        case "$rest" in "$SQ$BS$SQ$SQ"*) msg="$msg$SQ"; rest="${rest:4}" ;; *) break ;; esac
      done
      rest="${rest#\'}"
      ;;
    *) return 0 ;;
  esac

  # Text glued to the closing quote belongs to the same argument; the subject is then incomplete.
  case "$rest" in ""|["$END"]*|"$BS$NL"*) printf '%s' "$msg" ;; esac
}

SUBJECT="$(gw_subject "${CMD#*git commit}")"
[ -n "$SUBJECT" ] || exit 0

TYPES="$(gw_config_list 'commit_types' | tr '\n' '|')"
TYPES="${TYPES%|}"
[ -n "$TYPES" ] || TYPES="feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert"
SCOPES="$(gw_config_list 'commit_scopes')"
PROBLEM=""

HEADER='^([a-zA-Z]+)(\(([^()]+)\))?!?: .'
if [[ "$SUBJECT" =~ $HEADER ]]; then
  GIVEN="${BASH_REMATCH[1]}"
  SCOPE="${BASH_REMATCH[3]:-}"
  case "|$TYPES|" in
    *"|$GIVEN|"*) ;;
    *) PROBLEM="type '$GIVEN' is not one of: ${TYPES//|/, }" ;;
  esac
  if [ -z "$PROBLEM" ] && [ -n "$SCOPES" ] && [ -n "$SCOPE" ] \
    && ! printf '%s\n' "$SCOPES" | grep -Fxq -- "$SCOPE"; then
    PROBLEM="scope '$SCOPE' is not one of: $(printf '%s' "$SCOPES" | tr '\n' ' ')"
    PROBLEM="${PROBLEM% }"
  fi
else
  PROBLEM="missing the 'type(scope): ' prefix"
fi

# Planning ids belong in the branch name and the PR, never in the commit message. Only prefixes
# that are ids in this project count: UTF-8, SHA-256 and ISO-8601 have the same shape.
if [ -z "$PROBLEM" ]; then
  IDS="$( { printf '%s\n' CORE DATA PLAT INF TEST LIVE DRILL EVAL GL OP SEC BR US NFR
            gw_config_list 'tracks'
            gw_config 'tracker.project_key' ''; } | tr -cd 'A-Za-z0-9_\n' | grep . | tr '\n' '|')"
  if printf '%s' "$SUBJECT" | grep -Eq "(^|[^A-Za-z0-9_-])(${IDS%|})-[0-9]+([^A-Za-z0-9_]|\$)"; then
    PROBLEM="carries a ticket id — planning ids live in the branch name and the PR, not in commit messages"
  fi
fi

# Generated-by / AI attribution.
if [ -z "$PROBLEM" ] && printf '%s' "$SUBJECT" | grep -Eqi 'co-authored-by: *(claude|ai|gpt)|generated (with|by) '; then
  PROBLEM="contains AI attribution"
fi

[ -n "$PROBLEM" ] || exit 0

REASON="Commit subject: \"$SUBJECT\"
Problem: $PROBLEM.
Expected: type(scope): description  — e.g. feat(auth): reject expired refresh tokens
The release changelog is generated from these subjects, so a malformed one disappears from the release notes.
Allowed types: ${TYPES//|/, }"

if [ "$POLICY" = "enforce" ]; then
  printf 'Groundwork commit-lint (policy: enforce) blocked this commit.\n\n%s\n' "$REASON" >&2
  exit 2
fi

gw_context "PreToolUse" "Groundwork commit-lint (policy: warn) — the commit was allowed, but: $REASON"
