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

project_root() { cd "${CLAUDE_PROJECT_DIR:-.}" 2>/dev/null && pwd -P; }

# The nearest directory, from the file's own directory up to the project root and
# never above it, holding an executable formatter at the given path. Prints nothing
# when none does, or when the file is outside the project. A project may keep several
# toolchains in subdirectories (backend/ with uv, frontend/ with pnpm) and none at its
# root. Directories inside installed or vendored code (node_modules, .venv, vendor,
# .git) are never candidates: a formatter shipped there is not the project's own.
nearest_formatter_dir() {
  local file="$1" tool="$2" root dir
  root=$(project_root) || return 0
  dir=$(cd "$(dirname "$file")" 2>/dev/null && pwd -P) || return 0
  case "$dir/" in "$root"/*) ;; *) return 0 ;; esac
  while :; do
    case "${dir#"$root"}/" in
      */node_modules/* | */.venv/* | */vendor/* | */.git/*) ;;
      *) if [[ -x "$dir/$tool" ]]; then printf '%s\n' "$dir"; return 0; fi ;;
    esac
    if [[ "$dir" == "$root" ]]; then return 0; fi
    dir=$(dirname "$dir")
  done
}

format_py() {
  # A subproject's own, already-installed ruff is run directly — never through
  # `uv run`, which would create or sync that subproject's environment. At the root,
  # `uv run` keeps working as it always has.
  local root dir
  root=$(project_root) || root=""
  dir=$(nearest_formatter_dir "$1" .venv/bin/ruff)
  if [[ -n "$dir" && "$dir" != "$root" ]]; then
    "$dir/.venv/bin/ruff" format "$1" >/dev/null 2>&1 || true
  elif command -v uv >/dev/null 2>&1 && [[ -n "$root" && ( -f "$root/uv.lock" || -f "$root/pyproject.toml" ) ]]; then
    uv run ruff format "$1" >/dev/null 2>&1 || true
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
  dir=$(nearest_formatter_dir "$1" node_modules/.bin/prettier)
  if [[ -n "$dir" ]]; then
    "$dir/node_modules/.bin/prettier" --write "$1" >/dev/null 2>&1 || true
  elif command -v prettier >/dev/null 2>&1; then
    prettier --write "$1" >/dev/null 2>&1 || true
  fi
}

case "$file" in
  *.go)  format_go "$file" ;;
  *.py)  format_py "$file" ;;
  *.ts|*.tsx|*.js|*.jsx|*.mjs|*.cjs|*.json|*.md|*.vue|*.css|*.scss|*.less)
         format_js_ts "$file" ;;
esac
exit 0
