#!/usr/bin/env bash
# Regression tests for the hooks. Needs bash, git and jq; touches nothing outside a temp dir.
#   ./tests/hooks.sh

set -uo pipefail
HOOKS="$(cd "$(dirname "${BASH_SOURCE[0]}")/../hooks/scripts" && pwd)"
command -v jq > /dev/null || { echo "These tests need jq, and so do the hooks. On macOS: brew install jq"; exit 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
TMP="$(cd "$TMP" && pwd -P)"
REPO="$TMP/repo"
mkdir "$REPO"
printf 'bash %s, %s, %s\n' "$BASH_VERSION" "$(jq --version)" "$(uname -s)"
export CLAUDE_PLUGIN_DATA="$REPO/.data"
git -C "$REPO" init -q
mkdir -p "$REPO/design"
FAILED=0
PASSED=0

check() { # <name> <expected> <actual>
  if [ "$2" = "$3" ]; then
    PASSED=$((PASSED + 1))
  else
    FAILED=$((FAILED + 1))
    printf 'FAIL  %s: expected %s, got %s\n' "$1" "$2" "$3"
  fi
}

config() { cat > "$REPO/.groundwork.yaml"; }

lint() { # <allow|block> <command>
  local got=allow
  jq -nc --arg c "$2" --arg d "$REPO" '{cwd: $d, tool_input: {command: $c}}' \
    | "$HOOKS/commit-lint.sh" > /dev/null 2>&1
  case $? in 0) ;; 2) got=block ;; *) got=crash ;; esac
  check "$2" "$1" "$got"
}

drift() { # <remind|quiet> <session> <file>
  local got=quiet
  [ -n "$(jq -nc --arg f "$REPO/$3" --arg d "$REPO" --arg s "$2" \
    '{cwd: $d, session_id: $s, tool_input: {file_path: $f}}' | "$HOOKS/design-drift.sh")" ] && got=remind
  check "$2: $3" "$1" "$got"
}

# --- commit-lint -----------------------------------------------------------------------------
config <<'YAML'
policy:
  conventional_commits: enforce
YAML

lint allow 'git status'
lint allow 'git commit'
lint allow 'git commit --amend --no-edit'
lint allow 'git commit -F message.txt'
lint allow 'git commit -m "feat(auth): reject expired tokens"'
lint allow 'git commit -m "feat(api,ui)!: drop v1"'
lint allow 'git add -A && git commit -am "fix: handle empty input" && git push'
lint allow 'git commit --author="A B <a@b.c>" -m "fix: handle empty input"'
lint block 'git commit -m "bad message"'
lint block "git commit -am 'bad message'"
lint block 'git commit --message="bad message"'
lint block 'git commit --amend -m "bad message"'
lint block 'git commit -m "feature: wrong type"'
lint block 'git commit -m "Generated with a tool"'

# Names that only look like ticket ids.
lint allow 'git commit -m "fix(parser): handle UTF-8 input"'
lint allow 'git commit -m "feat(auth): use SHA-256 for tokens"'
lint allow 'git commit -m "fix(dates): accept ISO-8601 offsets"'
lint block 'git commit -m "feat(core): CORE-3 add the parser"'
lint block 'git commit -m "feat(core): add the parser (US-012)"'

# Later -m flags are body paragraphs, and a later command is not part of this one.
lint allow 'git commit -m "feat: add export" -m "Longer body text."'
lint block 'git commit -m "bad message" -m "feat: not the subject"'
lint allow 'git commit --amend --no-edit; tool -m "bad message"'

# Multi-line and heredoc messages.
lint allow $'git commit -m "feat: add export\n\nBody text."'
lint block $'git commit -m "bad message\n\nBody text."'
lint block $'git commit -m \'bad message\n\nBody text.\''
lint allow $'git commit -m "$(cat <<\'EOF\'\nfeat: add export\n\nBody (with "quotes").\nEOF\n)"'
lint block $'git commit -m "$(cat <<\'EOF\'\nbad message\n\nBody text.\nEOF\n)"'
lint block $'git add . && git commit -m "$(cat <<EOF\n\nbad message\nEOF\n)"'
lint block $'git commit \\\n  -m "bad message"'

# Quoting inside the subject, and messages only the shell can resolve.
lint allow 'git commit -m "fix: \"quoted\" start"'
lint allow "git commit -m 'fix: '\\''quoted'\\'' start'"
lint allow 'git commit -m "$MESSAGE"'
lint allow 'git commit -m "$(make-message)"'
lint allow 'git commit -m "fix: escape \`ls\` and \$HOME"'
lint block 'git commit -m "escape \`ls\` and \$HOME"'
lint allow $'git commit -m "$(cat <<\'EOF\'\ntest: cover `export`\nEOF\n)"'
lint block $'git commit -m "$(cat <<\'EOF\'\ncover `export`\nEOF\n)"'

# Configured lists, in both YAML spellings.
config <<'YAML'
tracks: [WEB]
tracker:
  project_key: ACME
policy:
  conventional_commits: enforce
  commit_types: [feat,
    fix]
  commit_scopes:
    - api   # the public one
    - "ui"
YAML
lint allow 'git commit -m "feat(api): add export"'
lint allow 'git commit -m "fix(ui): align header"'
lint allow 'git commit -m "fix: align header"'
lint block 'git commit -m "fix(db): add index"'
lint block 'git commit -m "docs: not a configured type"'
lint block 'git commit -m "fix: ACME-42 align header"'
lint block 'git commit -m "fix: WEB-7 align header"'

# warn explains without blocking; off and an unadopted repository stay silent.
config <<< $'policy:\n  conventional_commits: warn'
lint allow 'git commit -m "bad message"'
config <<< $'policy:\n  conventional_commits: off'
lint allow 'git commit -m "bad message"'

# --- design-drift ----------------------------------------------------------------------------
config <<< $'paths:\n  design: design/\n  code: []\n  exclude: []'
drift remind first src/a.py
drift quiet first src/b.py
drift quiet first design/architecture.md
drift quiet first src/c.py
drift quiet design-first design/architecture.md
drift quiet design-first src/a.py
drift quiet not-code README.md
drift quiet not-code tests/a.py

config <<< $'paths:\n  design: design/\n  code:\n    - src/\n    - lib\n  exclude: [src/generated/]'
drift quiet lists tools/a.py
drift quiet lists src/generated/a.py
drift remind lists lib/a.py

# A project opened through a symlink, and a session started in a subdirectory of one.
config <<< $'paths:\n  design: design/\n  code: [src/]'
ln -s "$REPO" "$TMP/link"
mkdir -p "$REPO/src"
REAL="$REPO"
REPO="$TMP/link"
drift remind symlink src/a.py
drift quiet symlink-design design/architecture.md
drift quiet symlink-design src/a.py
REPO="$TMP/link/src"
drift remind symlink-subdir a.py
REPO="$REAL"

# --- every hook fails open -------------------------------------------------------------------
for hook in commit-lint design-drift session-context; do
  printf 'not json' | (cd "$REPO" && "$HOOKS/$hook.sh") > /dev/null 2>&1
  check "$hook on a malformed payload" 0 $?
done

printf '%d passed, %d failed\n' "$PASSED" "$FAILED"
[ "$FAILED" -eq 0 ]
