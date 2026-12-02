#!/usr/bin/env bash
# maruda Auto-Factory guard — enforced by a job with no agent in it.
#
# Compares what is staged in the index with a base commit and refuses anything
# an unattended change must not contain. The agent that wrote the change judged
# it eligible; this script does not take its word for it.
#
#   usage: maruda-auto-guard.sh <base-commit>
#
# Limits come from the environment (the workflow's `env:` is the one place they
# are set):
#   MARUDA_AUTO_MAX_FILES        changed files                 (default 5)
#   MARUDA_AUTO_MAX_LINES        added + deleted lines         (default 200)
#   MARUDA_AUTO_MAX_PATCH_BYTES  size of the whole patch       (default 50000)
#   MARUDA_AUTO_EXTRA_PROTECTED  extra path globs, one per line, matched
#                                case-insensitively against the full path
#
# Exit 0: the staged change is within the limits. Exit 1: it is not; every
# reason is printed, one per line, prefixed with "guard:". Exit 2: usage error.
#
# Always run the copy that belongs to the BASE commit, from outside the tree
# being checked — never a copy the change itself could have rewritten.
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: $(basename "$0") <base-commit>" >&2
  exit 2
fi
BASE="$1"
if ! git rev-parse --verify --quiet "${BASE}^{commit}" >/dev/null; then
  echo "guard: base commit '$BASE' does not exist in this repository" >&2
  exit 2
fi

MAX_FILES="${MARUDA_AUTO_MAX_FILES:-5}"
MAX_LINES="${MARUDA_AUTO_MAX_LINES:-200}"
MAX_PATCH_BYTES="${MARUDA_AUTO_MAX_PATCH_BYTES:-50000}"
EXTRA_PROTECTED="${MARUDA_AUTO_EXTRA_PROTECTED:-}"
for pair in "MARUDA_AUTO_MAX_FILES=$MAX_FILES" "MARUDA_AUTO_MAX_LINES=$MAX_LINES" "MARUDA_AUTO_MAX_PATCH_BYTES=$MAX_PATCH_BYTES"; do
  if [[ ! "${pair#*=}" =~ ^[0-9]+$ ]]; then
    echo "guard: ${pair%%=*} must be a non-negative integer, got '${pair#*=}'" >&2
    exit 2
  fi
done

violations=0
fail() {
  echo "guard: $1" >&2
  violations=$((violations + 1))
}

# Why a path is protected, or nothing if it is not. Matching is on the
# lower-cased path: names are an approximation, and a miss here is caught only
# by the review and the person who merges — so the list errs towards refusing.
protected_reason() {
  local path="$1" lower base
  lower="$(printf '%s' "$path" | tr '[:upper:]' '[:lower:]')"
  base="${lower##*/}"

  case "$lower" in
    .github/* | */.github/*) echo "CI and repository automation (.github/)"; return ;;
    .claude/* | */.claude/*) echo "agent harness (.claude/)"; return ;;
    .claude-plugin/* | */.claude-plugin/*) echo "agent plugin manifest (.claude-plugin/)"; return ;;
    .gemini/* | */.gemini/* | .cursor/* | */.cursor/* | .codex/* | */.codex/* | .windsurf/* | */.windsurf/* | .clinerules/* | */.clinerules/* | .github/copilot*)
      echo "another agent's configuration"; return ;;
    .vscode/* | */.vscode/* | .idea/* | */.idea/* | .zed/* | */.zed/* | .fleet/* | */.fleet/*) echo "editor tasks and settings that run commands"; return ;;
    .config/lefthook* | */.config/lefthook* | .lefthook/* | */.lefthook/* | .lefthook-local/* | */.lefthook-local/*)
      echo "runs commands on checkout or commit (lefthook)"; return ;;
    .semgrep/* | */.semgrep/*) echo "scanner rules (.semgrep/)"; return ;;
    .husky/* | */.husky/* | .githooks/* | */.githooks/*) echo "git hooks"; return ;;
    migrations/* | */migrations/*) echo "data migration (migrations/)"; return ;;
    .circleci/* | */.circleci/* | .buildkite/* | */.buildkite/* | .gitlab/* | */.gitlab/* | .devcontainer/* | */.devcontainer/*)
      echo "CI or build environment of another system"; return ;;
    .cargo/* | */.cargo/* | .yarn/* | */.yarn/* | .bundle/* | */.bundle/*)
      echo "package manager configuration directory"; return ;;
  esac
  case "$base" in
    claude.md | agents.md | gemini.md | .mcp.json | .cursorrules | .windsurfrules | .clinerules | copilot-instructions.md)
      echo "agent instructions or tools ($base)"; return ;;
    *.code-workspace) echo "editor tasks and settings that run commands ($base)"; return ;;
    .envrc | lefthook.* | .lefthook.* | lefthook-local.* | .lefthook-local.* | .lintstagedrc | .lintstagedrc.* | lint-staged.config.*)
      echo "runs commands on checkout or commit ($base)"; return ;;
    .semgrepignore | .gitleaks.toml | .gitleaksignore | .pr_agent.toml | .pre-commit-config.yaml | .trivyignore)
      echo "scanner or hook configuration ($base)"; return ;;
    .gitmodules | .gitattributes) echo "changes how git itself treats the tree ($base)"; return ;;
    package.json | package-lock.json | npm-shrinkwrap.json | pnpm-lock.yaml | pnpm-workspace.yaml | yarn.lock | bun.lock | bun.lockb | \
      go.mod | go.sum | go.work | go.work.sum | pyproject.toml | uv.lock | poetry.lock | pipfile | pipfile.lock | setup.py | setup.cfg | \
      cargo.toml | cargo.lock | gemfile | gemfile.lock | composer.json | composer.lock | *.lock | requirements*.txt)
      echo "dependency manifest or lockfile ($base)"; return ;;
    dockerfile | dockerfile.* | *.dockerfile | docker-compose*.yml | docker-compose*.yaml | compose.yml | compose.yaml)
      echo "container build or runtime definition ($base)"; return ;;
    .env | .env.*) echo "environment file ($base)"; return ;;
    # Where packages come from, and which tool versions run them.
    .npmrc | .yarnrc | .yarnrc.yml | .pnpmfile.cjs | pnpmfile.cjs | pip.conf | .pypirc | uv.toml | bunfig.toml | nuget.config | \
      .tool-versions | mise.toml | .mise.toml | .nvmrc | .node-version | .python-version | .ruby-version | rust-toolchain | rust-toolchain.toml | go.env)
      echo "package source or toolchain version ($base)"; return ;;
    # What the build and the task runner execute.
    makefile | gnumakefile | *.mk | justfile | taskfile.yml | taskfile.yaml | rakefile | build.gradle | build.gradle.kts | pom.xml | \
      .gitlab-ci.yml | jenkinsfile | .travis.yml | azure-pipelines.yml | bitbucket-pipelines.yml | cloudbuild.yaml | cloudbuild.yml)
      echo "build or CI definition ($base)"; return ;;
    # The checks themselves: what lint, the type checker and the test runner are told to do.
    tsconfig.json | tsconfig.*.json | jsconfig.json | eslint.config.* | .eslintrc | .eslintrc.* | .eslintignore | .prettierrc | .prettierrc.* | .prettierignore | \
      biome.json | biome.jsonc | jest.config.* | vitest.config.* | vite.config.* | playwright.config.* | .mocharc | .mocharc.* | .nycrc | .nycrc.* | .c8rc | .c8rc.* | \
      pytest.ini | tox.ini | noxfile.py | conftest.py | .coveragerc | mypy.ini | .mypy.ini | ruff.toml | .ruff.toml | .flake8 | .pylintrc | pyrightconfig.json | \
      .golangci.yml | .golangci.yaml | .golangci.toml | .editorconfig | .rubocop.yml | phpunit.xml | phpunit.xml.dist | phpstan.neon | codecov.yml | .codecov.yml | sonar-project.properties)
      echo "lint, type-check, test or coverage configuration ($base)"; return ;;
  esac
  local word
  for word in auth login payment billing security crypto secret; do
    case "$lower" in
      *"$word"*) echo "path contains '$word'"; return ;;
    esac
  done

  # Project-specific additions: globs, one per line, against the full path.
  local pattern
  while IFS= read -r pattern; do
    pattern="$(printf '%s' "$pattern" | tr '[:upper:]' '[:lower:]')"
    [[ -z "${pattern// /}" ]] && continue
    # shellcheck disable=SC2254  # the pattern is meant to be a glob
    case "$lower" in
      $pattern) echo "matches the project's protected pattern '$pattern'"; return ;;
    esac
  done <<<"$EXTRA_PROTECTED"
}

# ── Files: status, type, mode, path ──────────────────────────────────────────
# --no-renames: a rename is a delete plus an add, so both ends are checked.
files=0
while IFS= read -r -d '' meta && IFS= read -r -d '' path; do
  files=$((files + 1))
  # meta: ":<old mode> <new mode> <old sha> <new sha> <status>"
  read -r old_mode new_mode _ _ status <<<"${meta#:}"

  if [[ "$path" == *$'\n'* || "$path" == *$'\r'* || "$path" == *$'\t'* ]]; then
    fail "a path contains a control character (refusing to describe it)"
    continue
  fi

  case "$status" in
    A)
      [[ "$new_mode" == "100644" ]] || fail "$path: added with mode $new_mode — only regular, non-executable files may be added"
      ;;
    M)
      case "$new_mode" in
        100644 | 100755) ;;
        *) fail "$path: is not a regular file (mode $new_mode)" ;;
      esac
      [[ "$old_mode" == "$new_mode" ]] || fail "$path: file mode changed ($old_mode → $new_mode)"
      ;;
    D)
      case "$old_mode" in
        100644 | 100755) ;;
        *) fail "$path: deletes something that is not a regular file (mode $old_mode)" ;;
      esac
      ;;
    *)
      fail "$path: unsupported change type '$status'"
      ;;
  esac

  reason="$(protected_reason "$path")"
  [[ -z "$reason" ]] || fail "$path: protected — $reason"
done < <(git diff --cached --raw -z --no-renames --no-abbrev "$BASE" --)

if [[ "$files" -eq 0 ]]; then
  fail "the change is empty — there is nothing to publish"
fi
if [[ "$files" -gt "$MAX_FILES" ]]; then
  fail "$files files changed — the limit is $MAX_FILES"
fi

# ── Lines and binaries ───────────────────────────────────────────────────────
lines=0
while IFS= read -r -d '' entry; do
  added="${entry%%$'\t'*}"
  rest="${entry#*$'\t'}"
  deleted="${rest%%$'\t'*}"
  name="${rest#*$'\t'}"
  if [[ "$added" == "-" || "$deleted" == "-" ]]; then
    fail "$name: binary content"
    continue
  fi
  lines=$((lines + added + deleted))
done < <(git diff --cached --numstat -z --no-renames "$BASE" --)
if [[ "$lines" -gt "$MAX_LINES" ]]; then
  fail "$lines lines added or deleted — the limit is $MAX_LINES"
fi

# ── Size of the patch as a whole ─────────────────────────────────────────────
# Line counts say nothing about one enormous line; bytes do.
patch_bytes="$(git diff --cached --binary --no-renames "$BASE" -- | wc -c | tr -d '[:space:]')"
if [[ "$patch_bytes" -gt "$MAX_PATCH_BYTES" ]]; then
  fail "the patch is $patch_bytes bytes — the limit is $MAX_PATCH_BYTES"
fi

if [[ "$violations" -gt 0 ]]; then
  echo "guard: REFUSED — $violations reason(s) above ($files files, $lines lines, $patch_bytes bytes)" >&2
  exit 1
fi
echo "guard: ok — $files files, $lines lines, $patch_bytes bytes (limits: $MAX_FILES files, $MAX_LINES lines, $MAX_PATCH_BYTES bytes)"
