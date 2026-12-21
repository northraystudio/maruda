#!/usr/bin/env bash
# PostToolUse hook (matcher: Write|Edit) — format the file that was just written.
# Always exits 0: formatting is best-effort and must never block the session.
set -euo pipefail

command -v jq >/dev/null 2>&1 || { cat >/dev/null; exit 0; }

input=$(cat)
file=$(echo "$input" | jq -r '.tool_input.file_path // empty' 2>/dev/null) || exit 0
[[ -z "$file" || ! -f "$file" ]] && exit 0

# Installed skills belong to their installer (npx skills / skills-lock.json),
# not to this project's formatter.
case "$file" in
  .claude/skills/* | */.claude/skills/*) exit 0 ;;
esac

format_go() {
  if command -v goimports >/dev/null 2>&1; then
    goimports -w "$1" >/dev/null 2>&1 || gofmt -w "$1" >/dev/null 2>&1 || true
  else
    gofmt -w "$1" >/dev/null 2>&1 || true
  fi
}

# The nearest directory, from the file's own directory up to the project root and
# never above it, that holds one of the given markers. Prints nothing when none does,
# or when the file is outside the project. A project may keep several toolchains in
# subdirectories (backend/ with uv, frontend/ with pnpm) and none at its root.
nearest_dir() {
  local file="$1" root dir m
  shift
  root=$(cd "${CLAUDE_PROJECT_DIR:-.}" 2>/dev/null && pwd -P) || return 0
  dir=$(cd "$(dirname "$file")" 2>/dev/null && pwd -P) || return 0
  case "$dir/" in "$root"/*) ;; *) return 0 ;; esac
  while :; do
    for m in "$@"; do
      if [[ -e "$dir/$m" ]]; then printf '%s\n' "$dir"; return 0; fi
    done
    if [[ "$dir" == "$root" ]]; then return 0; fi
    dir=$(dirname "$dir")
  done
}

format_py() {
  local dir abs
  dir=$(nearest_dir "$1" uv.lock pyproject.toml)
  if [[ -n "$dir" ]] && command -v uv >/dev/null 2>&1; then
    abs="$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1")"
    uv run --directory "$dir" ruff format "$abs" >/dev/null 2>&1 || true
  elif command -v ruff >/dev/null 2>&1; then
    ruff format "$1" >/dev/null 2>&1 || true
  elif command -v black >/dev/null 2>&1; then
    black -q "$1" >/dev/null 2>&1 || true
  fi
}

format_js_ts() {
  # Only run a locally-installed, lockfile-pinned Prettier. Never fall back to
  # `npx --yes`: that downloads and executes unpinned registry code on every edit.
  local dir
  dir=$(nearest_dir "$1" node_modules/.bin/prettier)
  if [[ -n "$dir" && -x "$dir/node_modules/.bin/prettier" ]]; then
    "$dir/node_modules/.bin/prettier" --write "$1" >/dev/null 2>&1 || true
  elif command -v prettier >/dev/null 2>&1; then
    prettier --write "$1" >/dev/null 2>&1 || true
  fi
}

case "$file" in
  *.go)  format_go "$file" ;;
  *.py)  format_py "$file" ;;
  *.ts|*.tsx|*.js|*.jsx|*.mjs|*.cjs|*.json|*.md)
         format_js_ts "$file" ;;
esac
exit 0
