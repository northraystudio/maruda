#!/usr/bin/env bash
# Automated checks for the harness installer and hook templates.
# Usage: bash harness/tests/run.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SETUP="$ROOT/harness/scripts/setup.sh"
HOOKS="$ROOT/harness/templates/hooks"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
# ci.yml, security-scan.yml, .gitleaks.toml, .semgrepignore + maruda's shared Semgrep rules
# (rule files only — fixtures are not shipped, #37)
SHARED_RULES="$ROOT/skills/vulnerability-scan/rules"
shared_rule_files() { find "$SHARED_RULES" -maxdepth 1 -type f \( -name '*.yml' -o -name '*.yaml' \) ! -name '*.test.yml' ! -name '*.test.yaml'; }
CI_FILES=$((4 + $(shared_rule_files | wc -l)))

PASS=0
FAIL=0
ok()   { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); printf 'FAIL  %s\n' "$1"; }
check() { # $1 description, $2 command (eval'd)
  if eval "$2" >/dev/null 2>&1; then ok "$1"; else bad "$1"; fi
}

# ── 1. Full generation (go+ts, pnpm) ─────────
mkdir -p "$WORK/full"
bash "$SETUP" --target "$WORK/full" --langs go,typescript --pm pnpm >"$WORK/full.out" 2>&1
for f in CLAUDE.md .claude/settings.json .claude/hooks/post-write-format.sh \
         .claude/hooks/pre-bash-guard.sh .claude/rules/maruda-cycle.md \
         .github/workflows/ci.yml .github/workflows/security-scan.yml \
         .gitleaks.toml .semgrepignore .gitignore .env.example; do
  check "full: $f exists" "[[ -f '$WORK/full/$f' ]]"
done
check "full: ci.yml has push trigger"            "grep -q 'push:' '$WORK/full/.github/workflows/ci.yml'"
check "full: ci.yml is strict (no --if-present)" "! grep -q -- '--if-present' '$WORK/full/.github/workflows/ci.yml'"
check "full: only trivy is continue-on-error"    "[[ \$(grep -c 'continue-on-error: true' '$WORK/full/.github/workflows/security-scan.yml') -eq 1 ]]"
check "full: scan has push trigger"              "grep -q 'push:' '$WORK/full/.github/workflows/security-scan.yml'"
check "full: format hook never invokes npx"      "! grep -Eq '^[^#]*\bnpx\b' '$WORK/full/.claude/hooks/post-write-format.sh'"
check "full: checklist reports protection state" "grep -q 'protection:' '$WORK/full.out'"
check "full: node preflight validates scripts"   "grep -q 'Validate required package scripts' '$WORK/full/.github/workflows/ci.yml'"
check "full: go.mod guard before setup-go"       "grep -q 'Check go.mod exists' '$WORK/full/.github/workflows/ci.yml'"
check "full: golangci-lint cache pinned by SHA"  "grep -q 'actions/cache@0057852bfaa89a56745cba8c7296529d2fc39830' '$WORK/full/.github/workflows/ci.yml'"
check "full: TS job has Typecheck step"          "grep -q 'name: Typecheck' '$WORK/full/.github/workflows/ci.yml'"
check "full: harness-checklist.md written"       "[[ -f '$WORK/full/docs/harness-checklist.md' ]]"
check "full: coding principles installed"        "[[ -f '$WORK/full/.claude/rules/coding-principles.md' ]]"
check "full: cycle rules carry build check"      "grep -q 'Check before building' '$WORK/full/.claude/rules/maruda-cycle.md'"
check "full: go + ts rules installed"           "[[ -f '$WORK/full/.claude/rules/go.md' && -f '$WORK/full/.claude/rules/typescript.md' ]]"
# Required status checks must be reported on every PR: a path-filtered workflow
# never reports, and `--protect` would then block docs-only PRs forever (#80).
check "full: ci.yml has no paths filter"            "! grep -qE '^[[:space:]]+paths(-ignore)?:' '$WORK/full/.github/workflows/ci.yml'"
check "full: security-scan.yml has no paths filter" "! grep -qE '^[[:space:]]+paths(-ignore)?:' '$WORK/full/.github/workflows/security-scan.yml'"
check "full: ci.yml has no unrendered placeholder"  "! grep -qE '(^|[^\$])\{\{[A-Z_]+\}\}' '$WORK/full/.github/workflows/ci.yml'"

# ── Language-variant CI jobs ─────────────────
mkdir -p "$WORK/jsonly" "$WORK/pyonly"
bash "$SETUP" --target "$WORK/jsonly" --langs javascript --pm npm >/dev/null 2>&1
check "js-only: no Typecheck step"               "! grep -q 'name: Typecheck' '$WORK/jsonly/.github/workflows/ci.yml'"
check "js-only: required list lacks typecheck"   "! grep -q \"'typecheck'\" '$WORK/jsonly/.github/workflows/ci.yml'"
bash "$SETUP" --target "$WORK/pyonly" --langs python >/dev/null 2>&1
check "python: pytest exit-5 annotated"          "grep -q 'No tests collected' '$WORK/pyonly/.github/workflows/ci.yml'"
check "python: python rules installed"           "[[ -f '$WORK/pyonly/.claude/rules/python.md' ]]"
check "python: no go rules"                      "[[ ! -f '$WORK/pyonly/.claude/rules/go.md' ]]"
check "python: no node audit job"                "! grep -q 'dep-audit-node' '$WORK/pyonly/.github/workflows/security-scan.yml'"
check "python: all CI files written (no abort)"  "[[ -f '$WORK/pyonly/.gitleaks.toml' && -f '$WORK/pyonly/.semgrepignore' ]]"
mkdir -p "$WORK/bunts"
check "bun: setup exits 0 without audit job"     "bash '$SETUP' --target '$WORK/bunts' --langs typescript --pm bun"
if python3 -c 'import yaml' >/dev/null 2>&1; then
  check "yaml: js-only ci.yml parses" "python3 -c \"import yaml; yaml.safe_load(open('$WORK/jsonly/.github/workflows/ci.yml'))\""
  check "yaml: py-only ci.yml parses" "python3 -c \"import yaml; yaml.safe_load(open('$WORK/pyonly/.github/workflows/ci.yml'))\""
fi

# ── Flow: integration branch & PR bases ─────
FULL_CI="$WORK/full/.github/workflows/ci.yml"
FULL_SCAN="$WORK/full/.github/workflows/security-scan.yml"
check "flow: PR base includes default branch"    "grep -qx '      - main' '$FULL_CI'"
for base in 'epic/**' 'feat/**' 'fix/**' 'refactor/**'; do
  check "flow: PR base includes $base"           "grep -qxF \"      - '$base'\" '$FULL_CI'"
done
# epic/** must appear in the pull_request filter only — pushes stay narrow.
check "flow: push trigger stays narrow (ci)"     "[[ \$(grep -cF \"epic/**\" '$FULL_CI') -eq 1 ]]"
check "flow: scan PR base includes epic"         "grep -qxF \"      - 'epic/**'\" '$FULL_SCAN'"
check "flow: push trigger stays narrow (scan)"   "[[ \$(grep -cF \"epic/**\" '$FULL_SCAN') -eq 1 ]]"
check "flow: default is individual in CLAUDE.md" "grep -q 'Default flow for several Issues at once: \`individual\`' '$WORK/full/CLAUDE.md'"
check "flow: default integration = --branch"     "grep -q 'PR integration branch: \`main\`' '$WORK/full/CLAUDE.md'"
check "flow: checklist reports flow"             "grep -q 'flow:.*integration branch: main | default: individual' '$WORK/full.out'"
check "flow: no unreplaced tokens in CLAUDE.md"  "! grep -Eq '\{\{[A-Z_]+\}\}' '$WORK/full/CLAUDE.md'"
check "flow: no unreplaced tokens in ci.yml"     "! grep -Eq '\{\{[A-Z_]+\}\}' '$FULL_CI'"

mkdir -p "$WORK/flow"
bash "$SETUP" --target "$WORK/flow" --langs go --integration-branch staging \
  --default-flow batch --pr-agent >"$WORK/flow.out" 2>&1
FLOW_CI="$WORK/flow/.github/workflows/ci.yml"
check "staging: recorded in CLAUDE.md"           "grep -q 'PR integration branch: \`staging\`' '$WORK/flow/CLAUDE.md'"
check "staging: default flow recorded"           "grep -q 'Default flow for several Issues at once: \`batch\`' '$WORK/flow/CLAUDE.md'"
check "staging: both branches are PR bases"      "grep -qx '      - main' '$FLOW_CI' && grep -qx '      - staging' '$FLOW_CI'"
# staging appears once in the pull_request filter and once in the push filter.
check "staging: push trigger covers staging"     "[[ \$(grep -cx '      - staging' '$FLOW_CI') -eq 2 ]]"
check "staging: pr-agent picks up staging"       "grep -qx '      - staging' '$WORK/flow/.github/workflows/pr-agent.yml'"
check "staging: checklist reports it"            "grep -q 'flow:.*integration branch: staging | default: batch' '$WORK/flow.out'"
check "flow: invalid --default-flow fails"       "! bash '$SETUP' --target '$WORK/flow' --langs go --default-flow bogus"
if python3 -c 'import yaml' >/dev/null 2>&1; then
  for y in ci.yml security-scan.yml pr-agent.yml; do
    check "yaml: staging $y parses" "python3 -c \"import yaml; yaml.safe_load(open('$WORK/flow/.github/workflows/$y'))\""
  done
fi

# ── Custom Semgrep rules (#27) ──────────────
check "rules: shared rules exist to ship" "[[ -n \"\$(shared_rule_files)\" ]]"
check "rules: shared rules copied to .semgrep/maruda" \
  "(for r in \$(shared_rule_files); do cmp -s \"\$r\" '$WORK/full/.semgrep/maruda/'\"\$(basename \"\$r\")\" || exit 1; done)"
check "rules: only rule files ship (no fixtures)" \
  "[[ \$(ls '$WORK/full/.semgrep/maruda' | wc -l) -eq \$(shared_rule_files | wc -l) ]]"
check "rules: .semgrepignore excludes rule fixtures" "grep -qx '.semgrep/' '$WORK/full/.semgrepignore'"
check "rules: checklist asks to commit .semgrep/"   "grep -q '\`.semgrep/\`' '$WORK/full/docs/harness-checklist.md'"
# Run the generated "Run Semgrep" step with a stub semgrep that prints its args:
# rules present → --config .semgrep is passed; none → the scan is unchanged.
if python3 -c 'import yaml' >/dev/null 2>&1; then
  python3 -c "import yaml,sys; wf=yaml.safe_load(open('$FULL_SCAN')); print(next(s['run'] for s in wf['jobs']['semgrep']['steps'] if s.get('name')=='Run Semgrep'))" >"$WORK/semgrep-step.sh"
  mkdir -p "$WORK/sg-stub/bin" "$WORK/sg-none" "$WORK/sg-empty/.semgrep/rules"
  # Stub semgrep: prints its args; with SG_FINDINGS=1 it behaves like real
  # semgrep with findings — exit 1 only when --error was passed, 0 otherwise.
  printf '#!/usr/bin/env bash\necho "$*"\nif [[ "${SG_FINDINGS:-0}" == 1 && " $* " == *" --error "* ]]; then exit 1; fi\n' >"$WORK/sg-stub/bin/semgrep"; chmod +x "$WORK/sg-stub/bin/semgrep"
  sg_args() { (cd "$1" && PATH="$WORK/sg-stub/bin:$PATH" bash -e "$WORK/semgrep-step.sh"); }
  # The step must still run the registry scan; only the custom-rule config is absent.
  sg_omits() { local out; out=$(sg_args "$1") || return 1
    grep -q -- '--config p/security-audit' <<<"$out" && ! grep -q -- '.semgrep' <<<"$out"; }
  check "rules: CI step passes .semgrep when rules exist" "mkdir -p '$WORK/sg-rules' && cp -r '$WORK/full/.semgrep' '$WORK/sg-rules/' && sg_args '$WORK/sg-rules' | grep -q -- '--config .semgrep'"
  check "rules: CI step omits .semgrep with no dir"       "sg_omits '$WORK/sg-none'"
  check "rules: CI step omits .semgrep when dir is empty" "sg_omits '$WORK/sg-empty'"
  # Semgrep's loader skips *.test.y*ml fixtures; counting them would pass a
  # --config with no rules and fail the job with exit 7 (#37).
  mkdir -p "$WORK/sg-fixtures/.semgrep/rules"
  touch "$WORK/sg-fixtures/.semgrep/rules/x.test.yaml" "$WORK/sg-fixtures/.semgrep/rules/y.test.yml" "$WORK/sg-fixtures/.semgrep/rules/x.ts"
  check "rules: CI step omits .semgrep with fixtures only" "sg_omits '$WORK/sg-fixtures'"
  # #34: the Semgrep job is a hard gate — a finding must fail the step.
  check "gate: semgrep step fails on a finding"     "! (SG_FINDINGS=1 sg_args '$WORK/sg-none')"
  check "gate: semgrep step passes with no finding" "SG_FINDINGS=0 sg_args '$WORK/sg-none'"
fi

# ── 2. YAML validity (needs python3 + pyyaml) ─
if python3 -c 'import yaml' >/dev/null 2>&1; then
  for y in ci.yml security-scan.yml; do
    check "yaml: $y parses" "python3 -c \"import yaml; yaml.safe_load(open('$WORK/full/.github/workflows/$y'))\""
  done
else
  echo "SKIP  yaml validation (python3/pyyaml unavailable)"
fi

# ── 3. Idempotent re-run keeps files ─────────
bash "$SETUP" --target "$WORK/full" --langs go,typescript --pm pnpm >"$WORK/rerun.out" 2>&1
check "rerun: hooks kept"      "grep -q 'installed=0 kept=4' '$WORK/rerun.out'"
check "rerun: CI kept"         "grep -q 'written=0 kept=$CI_FILES' '$WORK/rerun.out'"
check "rerun: CLAUDE.md up to date" "grep -q 'CLAUDE.md:  up to date' '$WORK/rerun.out'"
check "rerun: no proposals on identical content" "grep -q 'updates:    none' '$WORK/rerun.out'"

# ── 4. --minimal ─────────────────────────────
mkdir -p "$WORK/min"
bash "$SETUP" --target "$WORK/min" --minimal >/dev/null 2>&1
check "minimal: no CLAUDE.md"  "[[ ! -f '$WORK/min/CLAUDE.md' ]]"
check "minimal: no .github"    "[[ ! -d '$WORK/min/.github' ]]"
check "minimal: no shared rules" "[[ ! -d '$WORK/min/.semgrep' ]]"
check "minimal: hooks present" "[[ -f '$WORK/min/.claude/hooks/pre-bash-guard.sh' ]]"
check "minimal: principles yes, lang rules no" "[[ -f '$WORK/min/.claude/rules/coding-principles.md' && ! -f '$WORK/min/.claude/rules/go.md' ]]"

# ── 5. Component opt-outs ────────────────────
mkdir -p "$WORK/optout"
bash "$SETUP" --target "$WORK/optout" --langs go --no-ci --no-rules --no-env-guard --no-format-hook >/dev/null 2>&1
check "no-ci: no shared rules" "[[ ! -d '$WORK/optout/.semgrep' ]]"
check "optout: no rules"        "[[ ! -f '$WORK/optout/.claude/rules/maruda-cycle.md' ]]"
check "optout: no .env.example" "[[ ! -f '$WORK/optout/.env.example' ]]"
check "optout: no format hook"  "[[ ! -f '$WORK/optout/.claude/hooks/post-write-format.sh' ]]"
check "optout: no .github"      "[[ ! -d '$WORK/optout/.github' ]]"
if command -v jq >/dev/null 2>&1; then
  check "optout: settings drops format hook entry" \
    "! jq -e '.hooks.PostToolUse' '$WORK/optout/.claude/settings.json'"
  check "optout: settings keeps bash guard entry" \
    "jq -e '.hooks.PreToolUse' '$WORK/optout/.claude/settings.json'"
fi

# ── 6. settings.json merge preserves user hooks ──
mkdir -p "$WORK/merge/.claude"
printf '{"permissions":{"allow":["Bash(ls:*)"]},"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo user-hook"}]}]}}\n' \
  >"$WORK/merge/.claude/settings.json"
bash "$SETUP" --target "$WORK/merge" --langs go --no-ci >/dev/null 2>&1
if command -v jq >/dev/null 2>&1; then
  check "merge: user hook preserved"   "jq -e '.hooks.PreToolUse[].hooks[].command | select(. == \"echo user-hook\")' '$WORK/merge/.claude/settings.json'"
  check "merge: permissions preserved" "jq -e '.permissions.allow[0] == \"Bash(ls:*)\"' '$WORK/merge/.claude/settings.json'"
fi

# A re-run with the same arguments must leave settings.json byte-identical (#82)
if command -v jq >/dev/null 2>&1; then
  mkdir -p "$WORK/rerun"
  bash "$SETUP" --target "$WORK/rerun" --langs typescript --pm npm --no-ci >/dev/null 2>&1
  cp "$WORK/rerun/.claude/settings.json" "$WORK/rerun-settings.before"
  rerun_out="$(bash "$SETUP" --target "$WORK/rerun" --langs typescript --pm npm --no-ci 2>&1)"
  check "rerun: settings.json byte-identical"  "cmp -s '$WORK/rerun-settings.before' '$WORK/rerun/.claude/settings.json'"
  check "rerun: settings reported unchanged"   "grep -q 'settings:.*unchanged' <<<\"\$rerun_out\""
  check "rerun: no settings.json.new proposed" "[[ ! -f '$WORK/rerun/.claude/settings.json.new' ]]"
  # ...and a real change (a hook the user removed) is still merged back in
  jq 'del(.hooks.SessionStart)' "$WORK/rerun/.claude/settings.json" >"$WORK/rerun-settings.cut" && cp "$WORK/rerun-settings.cut" "$WORK/rerun/.claude/settings.json"
  bash "$SETUP" --target "$WORK/rerun" --langs typescript --pm npm --no-ci >/dev/null 2>&1
  check "rerun: a missing hook is merged back"  "jq -e '.hooks.SessionStart | length > 0' '$WORK/rerun/.claude/settings.json'"
  # ...and a user's own hook survives a second run without the file changing again
  cp "$WORK/merge/.claude/settings.json" "$WORK/merge-settings.before"
  bash "$SETUP" --target "$WORK/merge" --minimal >/dev/null 2>&1
  check "rerun: user hook kept on a second run" "jq -e '.hooks.PreToolUse[].hooks[].command | select(. == \"echo user-hook\")' '$WORK/merge/.claude/settings.json'"
  check "rerun: merged settings stay identical" "cmp -s '$WORK/merge-settings.before' '$WORK/merge/.claude/settings.json'"
fi

# ── 7. .env guard appends without clobbering ─
mkdir -p "$WORK/env"
printf 'node_modules/\n.env\n' >"$WORK/env/.gitignore"
bash "$SETUP" --target "$WORK/env" --minimal >/dev/null 2>&1
check "env: original line kept"   "grep -qxF 'node_modules/' '$WORK/env/.gitignore'"
check "env: .env not duplicated"  "[[ \$(grep -cxF '.env' '$WORK/env/.gitignore') -eq 1 ]]"
check "env: negation appended"    "grep -qxF '!.env.example' '$WORK/env/.gitignore'"
mkdir -p "$WORK/envdup"; printf 'node_modules/\n.env\n' >"$WORK/envdup/.gitignore"
bash "$SETUP" --target "$WORK/envdup" --langs typescript --no-ci >/dev/null 2>&1
check "env: node_modules not duplicated"       "[[ \$(grep -cxF 'node_modules/' '$WORK/envdup/.gitignore') -eq 1 ]]"
mkdir -p "$WORK/envgo"; bash "$SETUP" --target "$WORK/envgo" --langs go --no-ci >/dev/null 2>&1
check "env: go-only adds no dependency dirs"   "[[ -f '$WORK/envgo/.gitignore' ]] && ! grep -qE '^(node_modules/|\\.venv/|__pycache__/)\$' '$WORK/envgo/.gitignore'"
check "env: go-only still guards .env"         "grep -qxF '.env' '$WORK/envgo/.gitignore'"
mkdir -p "$WORK/envcrlf"; printf '.env\r\nnode_modules/\r\n' >"$WORK/envcrlf/.gitignore"
bash "$SETUP" --target "$WORK/envcrlf" --langs typescript --no-ci >/dev/null 2>&1
# A large existing file must not get the patterns again on every run (pipefail + SIGPIPE)
mkdir -p "$WORK/envbig"
{ printf '.env\n.env.*\n!.env.example\nnode_modules/\n'; for i in $(seq 1 6000); do printf 'generated/file-%05d.txt\n' "$i"; done; } >"$WORK/envbig/.gitignore"
bash "$SETUP" --target "$WORK/envbig" --langs typescript --no-ci >/dev/null 2>&1
envbig_out="$(bash "$SETUP" --target "$WORK/envbig" --langs typescript --no-ci 2>&1)"
check "env: large file is over a pipe buffer"   "[[ \$(wc -c <'$WORK/envbig/.gitignore') -gt 100000 ]]"
check "env: large file gets no duplicate lines" "[[ \$(grep -cxF '.env' '$WORK/envbig/.gitignore') -eq 1 && \$(grep -cxF 'node_modules/' '$WORK/envbig/.gitignore') -eq 1 ]]"
check "env: large file reports +0 lines"        "grep -q 'gitignore +0 lines' <<<\"\$envbig_out\""
check "env: CRLF lines are recognised"         "[[ \$(grep -c 'node_modules/' '$WORK/envcrlf/.gitignore') -eq 1 && \$(grep -cE '^\\.env.?\$' '$WORK/envcrlf/.gitignore') -eq 1 ]]"
# Dependency directories of the chosen languages are ignored too (#81)
check "env: ts install ignores node_modules"   "grep -qxF 'node_modules/' '$WORK/full/.gitignore'"
check "env: python install ignores .venv"      "grep -qxF '.venv/' '$WORK/pyonly/.gitignore' && grep -qxF '__pycache__/' '$WORK/pyonly/.gitignore'"
check "env: python-only has no node_modules"   "! grep -qxF 'node_modules/' '$WORK/pyonly/.gitignore'"
check "env: --no-env-guard writes no .gitignore" "[[ ! -f '$WORK/optout/.gitignore' ]]"
printf '.env' >"$WORK/env-nonl-seed"; mkdir -p "$WORK/envnl"; cp "$WORK/env-nonl-seed" "$WORK/envnl/.gitignore"
bash "$SETUP" --target "$WORK/envnl" --langs typescript --no-ci >/dev/null 2>&1
check "env: no trailing newline is not glued"  "grep -qxF '.env' '$WORK/envnl/.gitignore' && grep -qxF '.env.*' '$WORK/envnl/.gitignore' && grep -qxF 'node_modules/' '$WORK/envnl/.gitignore'"
# Every subset and order of the three env lines ends with .env/.env.local ignored and
# .env.example not ignored — judged by git itself, not by the order of lines (#85).
env_lines=('.env' '.env.*' '!.env.example')
env_orders=('' 0 1 2 01 10 02 20 12 21 012 021 102 120 201 210)
env_order_fail=""
for order in "${env_orders[@]}"; do
  d="$WORK/envorder-${order:-none}"; mkdir -p "$d"
  : >"$d/.gitignore"
  for ((i = 0; i < ${#order}; i++)); do printf '%s\n' "${env_lines[${order:i:1}]}" >>"$d/.gitignore"; done
  bash "$SETUP" --target "$d" --minimal >/dev/null 2>&1
  rerun_out="$(bash "$SETUP" --target "$d" --minimal 2>&1)"
  git -C "$d" init -q
  git -C "$d" check-ignore -q .env       || env_order_fail="$env_order_fail ${order:-none}:.env"
  git -C "$d" check-ignore -q .env.local || env_order_fail="$env_order_fail ${order:-none}:.env.local"
  ! git -C "$d" check-ignore -q .env.example || env_order_fail="$env_order_fail ${order:-none}:.env.example"
  grep -q 'gitignore +0 lines' <<<"$rerun_out" || env_order_fail="$env_order_fail ${order:-none}:rerun"
done
check "env: every existing order ignores .env/.env.local, not .env.example (${env_order_fail:-ok})" "[[ -z '$env_order_fail' ]]"

# ── 8. Bash guard deny/allow matrix ──────────
guard() { # $1 command string → prints decision or "allowed"
  local out
  out=$(printf '{"tool_input":{"command":%s}}' "$(printf '%s' "$1" | jq -Rs .)" | bash "$HOOKS/pre-bash-guard.sh")
  local d
  d=$(echo "$out" | jq -r '.hookSpecificOutput.permissionDecision // "allowed"' 2>/dev/null)
  echo "${d:-allowed}"
}
if command -v jq >/dev/null 2>&1; then
  while IFS='|' read -r expect cmd; do
    if [[ "$(guard "$cmd")" == "$expect" ]]; then ok "guard: $expect '$cmd'"; else bad "guard: expected $expect for '$cmd'"; fi
  done <<'CASES'
deny|rm -rf /
deny|rm -fr /
deny|rm -r -f /
deny|rm -rf -- /
deny|rm --recursive --force /
deny|rm -Rf /*
deny|rm -fr ~
deny|rm -rf ~/projects
deny|rm -rf $HOME
deny|rm -rf *
deny|sudo rm -rf /
deny|cd /tmp && rm -fr /
deny|bash -c "rm -fr /"
deny|echo $(rm -rf ~)
deny|git push -f origin main
deny|git push origin +main
deny|git push --force origin refs/heads/main
deny|git push --force-with-lease origin HEAD:main
deny|git -C repo push -uf origin master
deny|git push --force origin main>/dev/null
deny|git push --force origin main 2>&1
deny|git push --force "$(git remote)" main
deny|git push --force `git remote` main
deny|git push --force origin $(git branch --show-current)
deny|git push --force origin HEAD:`git branch --show-current`
deny|(git push --force "$(git remote)" main)
deny|(cd x && git push --force `git remote` HEAD:main 2>&1)
deny|git push --force origin {main,develop}
deny|git push --force origin {develop,main}
deny|git push --force "https://host/x(y).git" main
deny|git push --force-with-lease=main:abc123 origin
deny|git push --force-with-lease=main origin
deny|git push --force-with-lease=refs/heads/main:abc origin
deny|GIT push -f origin MAIN
deny|git push --force origin HEAD:heads/main
deny|git push --force origin heads/main
deny|git push --force origin +HEAD:heads/master
deny|git push --force origin HEAD:Heads/Main
deny|git push --force origin HEAD:refs/heads/master
deny|git push --force origin feat/x >main.log
deny|git push --force origin >/dev/null main
deny|git push --force origin 2>/dev/null main
deny|git push --force origin &>/dev/null main
deny|git push --force >/dev/null origin main
deny|git push --force origin 2>&1 main
deny|git push --force origin < /dev/null main
deny|rm -rf />/dev/null
deny|rm -rf >/dev/null /
deny|rm -rf 2>&1 /
deny|rm -rf 2> /dev/null ~
deny|rm -rf $(echo x) /
deny|(cd /tmp; rm -rf /)
deny|terraform destroy
deny|docker system prune -af
deny|echo x >> .env
allowed|terraform plan
allowed|rm -rf node_modules
allowed|rm -rf ./build
allowed|rm -f /tmp/x.log
allowed|rm -r ~/scratch-no-force
allowed|git push origin feature/x
allowed|git push origin main
allowed|git push --force origin feat/domain-model
allowed|git push --force-with-lease origin feat/maintenance-fix
allowed|git push origin +feat/x
allowed|git push --force "$(git remote)" feat/x
allowed|git push origin $(git branch --show-current)
allowed|git push --force origin feat/x >/dev/null 2>&1
allowed|rm -rf $(mktemp -d)
allowed|git push --force-with-lease=feat/x:abc123 origin
allowed|git push --follow-tags origin main
allowed|git push --force origin feat/main
allowed|git push --force origin HEAD:tags/main
allowed|rm -rf build >/dev/null 2>&1
allowed|kubectl delete pod my-pod
CASES
fi

# ── 8b. Hooks never fail on unparseable input; Stop output shape ──
if command -v jq >/dev/null 2>&1; then
  for h in pre-bash-guard.sh post-write-format.sh; do
    check "broken input: $h exits 0" "echo 'not json' | bash '$HOOKS/$h'"
  done
  # The guard must not depend on temp files: with file writes failing
  # (ulimit -f 0 breaks here-strings/heredocs), denials must still hold.
  guard_no_tmpfile() {
    printf '{"tool_input":{"command":%s}}' "$(printf '%s' "$1" | jq -Rs .)" \
      | bash -c 'trap "" XFSZ; ulimit -f 0; exec bash "$1"' _ "$HOOKS/pre-bash-guard.sh" 2>/dev/null \
      | jq -r '.hookSpecificOutput.permissionDecision // "allowed"' 2>/dev/null
  }
  for c in 'git push -f origin main' 'rm -fr /'; do
    if [[ "$(guard_no_tmpfile "$c")" == deny ]]; then ok "no temp file: deny '$c'"; else bad "no temp file: expected deny for '$c'"; fi
  done
  check "stop: systemMessage at top level" \
    "echo '{}' | bash '$HOOKS/stop-suggest-cycle.sh' | jq -e '(.systemMessage | type == \"string\") and (has(\"hookSpecificOutput\") | not)'"
fi

# ── 8c. Format hook leaves installed skills alone ──
mkdir -p "$WORK/fmt/bin" "$WORK/fmt/proj/.claude/skills/x"
printf '#!/usr/bin/env bash\necho formatted >>"%s/fmt/calls"\n' "$WORK" >"$WORK/fmt/bin/prettier"
chmod +x "$WORK/fmt/bin/prettier"
printf '# x\n' >"$WORK/fmt/proj/.claude/skills/x/SKILL.md"
printf '# y\n' >"$WORK/fmt/proj/README.md"
fmt() { jq -n --arg f "$1" '{tool_input:{file_path:$f}}' | PATH="$WORK/fmt/bin:$PATH" CLAUDE_PROJECT_DIR="$WORK/fmt/proj" bash "$HOOKS/post-write-format.sh"; }
if command -v jq >/dev/null 2>&1; then
  fmt "$WORK/fmt/proj/.claude/skills/x/SKILL.md"
  check "format: installed SKILL.md skipped" "[[ ! -f '$WORK/fmt/calls' ]]"
  fmt "$WORK/fmt/proj/README.md"
  check "format: project markdown still formatted" "[[ -f '$WORK/fmt/calls' ]]"
fi

# ── 8.5 Drift → *.new proposals; --force clears them ──
echo "# local tweak" >>"$WORK/full/.claude/hooks/pre-bash-guard.sh"
printf '# custom header\n' | cat - "$WORK/full/.github/workflows/ci.yml" >"$WORK/full/.github/workflows/ci.yml.tmp"
mv "$WORK/full/.github/workflows/ci.yml.tmp" "$WORK/full/.github/workflows/ci.yml"
bash "$SETUP" --target "$WORK/full" --langs go,typescript --pm pnpm >"$WORK/drift.out" 2>&1
check "drift: hook proposal written"     "[[ -f '$WORK/full/.claude/hooks/pre-bash-guard.sh.new' ]]"
check "drift: hook proposal executable"  "[[ -x '$WORK/full/.claude/hooks/pre-bash-guard.sh.new' ]]"
check "drift: original hook untouched"   "grep -q 'local tweak' '$WORK/full/.claude/hooks/pre-bash-guard.sh'"
check "drift: ci proposal written"       "[[ -f '$WORK/full/.github/workflows/ci.yml.new' ]]"
check "drift: original ci untouched"     "grep -q 'custom header' '$WORK/full/.github/workflows/ci.yml'"
check "drift: proposals listed in output" "grep -q 'proposed update files:' '$WORK/drift.out'"
bash "$SETUP" --target "$WORK/full" --langs go,typescript --pm pnpm --force >/dev/null 2>&1
check "force: overwrites drifted files"  "! grep -q 'local tweak' '$WORK/full/.claude/hooks/pre-bash-guard.sh'"
check "force: clears stale .new files"   "[[ ! -f '$WORK/full/.claude/hooks/pre-bash-guard.sh.new' && ! -f '$WORK/full/.github/workflows/ci.yml.new' ]]"

# ── 8.7 PR Agent (opt-in, advisory) ──────────
PA="$WORK/pragent"; mkdir -p "$PA"
PAW="$PA/.github/workflows/pr-agent.yml"
check "pr-agent: absent by default"            "[[ ! -f '$WORK/full/.github/workflows/pr-agent.yml' && ! -f '$WORK/full/.pr_agent.toml' ]]"
check "pr-agent: --minimal --pr-agent fails"   "! bash '$SETUP' --target '$PA' --minimal --pr-agent >/dev/null 2>&1"
bash "$SETUP" --target "$PA" --langs go --pr-agent >"$WORK/pragent.out" 2>&1
check "pr-agent: workflow + toml written"      "[[ -f '$PAW' && -f '$PA/.pr_agent.toml' ]]"
check "pr-agent: own status row, secret named" "grep -q 'pr-agent:   written=2 kept=0 proposed=0.*OPENAI_KEY' '$WORK/pragent.out'"
check "pr-agent: CI count unchanged"          "grep -q 'written=$CI_FILES kept=0 proposed=0 (ci.yml' '$WORK/pragent.out'"
# The action's own Dockerfile pulls a rolling image tag, so only an image
# digest pins the pr-agent version; both jobs must run the same one.
PA_USES_RE='uses: docker://pragent/pr-agent:[0-9]+[.][0-9]+[.][0-9]+-github_action@sha256:[0-9a-f]{64}$'
check "pr-agent: image pinned by digest"       "[[ \$(grep -cE '$PA_USES_RE' '$PAW') -eq 3 && \$(grep -c 'uses: ' '$PAW') -eq 3 ]]"
check "pr-agent: every job, same image"        "[[ \$(grep -oE '$PA_USES_RE' '$PAW' | sort -u | wc -l) -eq 1 ]]"
check "pr-agent: no qodo-ai action ref"        "! grep -q 'uses: qodo-ai/pr-agent' '$PAW'"
check "pr-agent: new Guide per run"            "grep -qx 'persistent_comment = false' '$PA/.pr_agent.toml' && grep -qx '\\[pr_reviewer\\]' '$PA/.pr_agent.toml'"
check "pr-agent: no keys 0.51 ignores"         "! grep -Eq '^(auto_improve|persistent_comment = true)' '$PA/.pr_agent.toml' && ! grep -qx '\\[pr_code_suggestions\\]' '$PA/.pr_agent.toml'"
check "pr-agent: ⚡ step in every job"          "[[ \$(grep -c 'name: Keep the ⚡ row in the Reviewer Guide' '$PAW') -eq 3 && \$(grep -c 'id: started' '$PAW') -eq 3 ]]"
check "pr-agent: ⚡ step is advisory"           "[[ \$(grep -c 'continue-on-error: true' '$PAW') -eq 3 ]] && grep -q 'if: \${{ !cancelled() }}' '$PAW'"
check "pr-agent: ⚡ step edits only its run"    "grep -q 'created_at >= \$since' '$PAW' && grep -q 'maruda:pr-agent-findings' '$PAW'"
check "pr-agent: ⚡ counts the review output"   "grep -qx 'enable_output = true' '$PA/.pr_agent.toml' && [[ \$(grep -c 'REVIEW_JSON: \${{ steps.pragent.outputs.review }}' '$PAW') -eq 3 && \$(grep -c 'id: pragent' '$PAW') -eq 3 ]]"
check "pr-agent: pull_request, never _target"  "grep -q '^  pull_request:' '$PAW' && ! grep -q 'pull_request_target' '$PAW'"
check "pr-agent: no workflow_run gate"         "! grep -q 'workflow_run' '$PAW'"
check "pr-agent: branch filter rendered"       "grep -qx '      - main' '$PAW' && grep -qxF \"      - 'epic/**'\" '$PAW'"
check "pr-agent: draft + fork guards"          "grep -q 'pull_request.draft == false' '$PAW' && grep -q 'head.repo.full_name == github.repository' '$PAW'"
check "pr-agent: slash cmd allowlist + prefix" "grep -q 'startsWith(github.event.comment.body' '$PAW' && grep -q '\"OWNER\",\"MEMBER\",\"COLLABORATOR\"' '$PAW'"
check "pr-agent: concurrency split by event"   "grep -q 'group: pr-agent-.*github.event_name' '$PAW' && grep -q 'cancel-in-progress: .*github.event_name == ' '$PAW'"
check "pr-agent: least-privilege permissions"  "grep -q '^  contents: read' '$PAW' && ! grep -q 'contents: write' '$PAW' && grep -q 'pull-requests: write' '$PAW'"
check "pr-agent: every job has a timeout"     "[[ \$(grep -c 'timeout-minutes:' '$PAW') -eq 3 ]]"
check "pr-agent: model lives in toml only"     "grep -q '^model = \"gpt-5.3-codex\"' '$PA/.pr_agent.toml' && ! grep -q 'config.model' '$PAW' && ! grep -q '^custom_model_max_tokens' '$PA/.pr_agent.toml'"
check "pr-agent: pushes re-run /review only"   "grep -q '^handle_push_trigger = true' '$PA/.pr_agent.toml' && grep -q '^push_commands = \[\"/review\"\]' '$PA/.pr_agent.toml' && ! grep -q 'pr_actions = .*synchronize' '$PA/.pr_agent.toml'"
check "pr-agent: checklist has secret step"    "grep -q 'OPENAI_KEY' '$PA/docs/harness-checklist.md'"
# #103: office/ PRs are not auto-reviewed (maruda-office writes their bodies);
# the ai:pr-review label runs /review alone; a label never cancels a review.
pa_job() { awk -v j="  $2:" '$0==j{f=1;print;next} f&&/^  [a-z-]+:$/{f=0} f' "$1"; }
pa_if() { pa_job "$1" "$2" | sed -n '/^    if: >-$/,/^    steps:$/p'; }
check "pr-agent: auto review skips office/"      "pa_if '$PAW' review | grep -qF \"!startsWith(github.event.pull_request.head.ref, 'office/')\""
check "pr-agent: auto review skips labeled"      "pa_if '$PAW' review | grep -qF \"github.event.action != 'labeled'\""
check "pr-agent: slash command keeps office/"    "pa_if '$PAW' slash-command | grep -q 'startsWith(github.event.comment.body' && ! pa_if '$PAW' slash-command | grep -q 'office/'"
check "pr-agent: labeled is a trigger"           "grep -qE '^    types: \\[opened, synchronize, reopened, ready_for_review, labeled\\]$' '$PAW'"
check "pr-agent: label job on ai:pr-review only" "pa_if '$PAW' label-review | grep -qF \"github.event.action == 'labeled'\" && pa_if '$PAW' label-review | grep -qF \"github.event.label.name == 'ai:pr-review'\""
check "pr-agent: label job keeps guards"         "pa_if '$PAW' label-review | grep -q 'pull_request.draft == false' && pa_if '$PAW' label-review | grep -q 'head.repo.full_name == github.repository'"
check "pr-agent: label job has no office/ skip"  "[[ -n \"\$(pa_if '$PAW' label-review)\" ]] && ! pa_if '$PAW' label-review | grep -q 'office/'"
check "pr-agent: label job runs review only"     "pa_job '$PAW' label-review | grep -qx '          args: -m pr_agent.cli --pr_url=\${{ github.event.pull_request.html_url }} review' && ! pa_job '$PAW' label-review | grep -v '^ *#' | grep -q 'describe'"
check "pr-agent: label job CLI credentials"      "pa_job '$PAW' label-review | grep -q 'GITHUB__USER_TOKEN: \${{ secrets.GITHUB_TOKEN }}' && pa_job '$PAW' label-review | grep -q 'OPENAI__KEY: \${{ secrets.OPENAI_KEY }}'"
check "pr-agent: label never cancels a review"   "grep '^  cancel-in-progress: ' '$PAW' | grep -qF \"github.event_name == 'pull_request' && github.event.action != 'labeled' }}\" && grep -qF \"format('-label-{0}', github.event.label.name)\" '$PAW'"
pa_bolt() { pa_job "$1" "$2" | sed -n '/^      # pr-agent posts each finding/,$p' | sed '/^$/d'; }
check "pr-agent: ⚡ step copies identical"       "[[ \$(pa_bolt '$PAW' review | wc -l) -gt 30 ]] && diff <(pa_bolt '$PAW' review) <(pa_bolt '$PAW' slash-command) >/dev/null && diff <(pa_bolt '$PAW' review) <(pa_bolt '$PAW' label-review) >/dev/null"
check "pr-agent: checklist names the label"      "grep -q 'ai:pr-review' '$PA/docs/harness-checklist.md'"
if python3 -c 'import yaml' >/dev/null 2>&1; then
  check "yaml: pr-agent.yml parses" "python3 -c \"import yaml; yaml.safe_load(open('$PAW'))\""
fi
if python3 -c 'import tomllib' >/dev/null 2>&1; then
  check "toml: .pr_agent.toml parses" "python3 -c \"import tomllib; tomllib.load(open('$PA/.pr_agent.toml','rb'))\""
fi
bash "$SETUP" --target "$PA" --langs go --pr-agent >"$WORK/pragent-rerun.out" 2>&1
check "pr-agent: rerun keeps both"             "grep -q 'pr-agent:   written=0 kept=2 proposed=0' '$WORK/pragent-rerun.out'"
echo "# local tweak" >>"$PA/.pr_agent.toml"
bash "$SETUP" --target "$PA" --langs go --pr-agent >"$WORK/pragent-drift.out" 2>&1
check "pr-agent: drift proposes .new"          "[[ -f '$PA/.pr_agent.toml.new' ]] && grep -q 'pr-agent:   written=0 kept=1 proposed=1' '$WORK/pragent-drift.out'"
PANC="$WORK/pragent-noci"; mkdir -p "$PANC"
bash "$SETUP" --target "$PANC" --langs go --no-ci --pr-agent >/dev/null 2>&1
check "pr-agent: composes with --no-ci"        "[[ -f '$PANC/.github/workflows/pr-agent.yml' && ! -f '$PANC/.github/workflows/ci.yml' ]]"
check "pr-agent: --no-ci checklist is PA-only" "grep -q 'OPENAI_KEY' '$PANC/docs/harness-checklist.md' && ! grep -q 'trivy' '$PANC/docs/harness-checklist.md'"
printf '# mine\n' >"$PANC/docs/harness-checklist.md"
bash "$SETUP" --target "$PANC" --langs go --no-ci --pr-agent >/dev/null 2>&1
check "pr-agent: existing checklist appended"  "grep -q '^# mine' '$PANC/docs/harness-checklist.md' && grep -q 'OPENAI_KEY' '$PANC/docs/harness-checklist.md'"
# --protect must never require the advisory job: a fake gh captures the payload.
PAP="$WORK/pragent-protect"; mkdir -p "$PAP/bin" "$PAP/target"
cat >"$PAP/bin/gh" <<'GH'
#!/usr/bin/env bash
# fake gh for tests: answers repo view, records the branch-protection PUT payload
case "$*" in
  "repo view --json nameWithOwner -q .nameWithOwner") echo "acme/demo" ;;
  "api -X PUT "*" --input "*) cp "${@: -1}" "$FAKE_GH_PAYLOAD" ;;
  *) exit 0 ;;
esac
GH
chmod +x "$PAP/bin/gh"
(cd "$PAP/target" && git init -q && git remote add origin https://example.invalid/acme/demo.git)
FAKE_GH_PAYLOAD="$PAP/payload.json" PATH="$PAP/bin:$PATH" \
  bash "$SETUP" --target "$PAP/target" --langs go --pr-agent --protect >"$WORK/pragent-protect.out" 2>&1
check "pr-agent: --protect payload captured"   "[[ -s '$PAP/payload.json' ]] && grep -q 'protection: applied' '$WORK/pragent-protect.out'"
check "pr-agent: never a required check"       "! grep -q 'PR Agent' '$PAP/payload.json' && grep -q 'SAST (Semgrep)' '$PAP/payload.json'"

# ── Supply chain: every action is SHA-pinned ──
# A tag can be repointed at any commit, so a tag reference does not pin
# anything. Run last, so every target generated above is covered.
unpinned_uses() { # $1: a .github/workflows directory → prints the unpinned count
  grep -rhE '\buses: ' "$1" 2>/dev/null \
    | grep -cvE 'uses: ([^@[:space:]]+@[0-9a-f]{40} # v[0-9]|docker://[^@[:space:]]+@sha256:[0-9a-f]{64}$)' || true
}
for t in full jsonly pyonly bunts flow; do
  wf="$WORK/$t/.github/workflows"
  [[ -d "$wf" ]] || continue
  check "pin: $t workflows are SHA-pinned" "[[ \$(unpinned_uses '$wf') -eq 0 ]]"
done
check "pin: pr-agent target is SHA-pinned"  "[[ \$(unpinned_uses '$PA/.github/workflows') -eq 0 ]]"
# Guard the guard: unpinned_uses must actually count an unpinned line,
# otherwise the checks above would pass on an empty or broken match.
mkdir -p "$WORK/pinprobe"
printf 'jobs:\n  a:\n    steps:\n      - uses: actions/checkout@v4\n' >"$WORK/pinprobe/probe.yml"
check "pin: detector counts a mutable tag" "[[ \$(unpinned_uses '$WORK/pinprobe') -eq 1 ]]"
printf 'jobs:\n  a:\n    steps:\n      - uses: docker://pragent/pr-agent:github_action\n' >"$WORK/pinprobe/probe.yml"
check "pin: detector counts a mutable image" "[[ \$(unpinned_uses '$WORK/pinprobe') -eq 1 ]]"

# ── 10. --plugin registers the marketplace ───
# Claude Code does not auto-install from settings, so the flag's whole job is
# writing two keys without disturbing anything already in settings.json.
if command -v jq >/dev/null 2>&1; then
  PL="$WORK/plugin"
  mkdir -p "$PL"
  bash "$SETUP" --target "$PL" --langs go --no-ci --plugin >"$WORK/plugin.out" 2>&1
  PLS="$PL/.claude/settings.json"
  check "plugin: marketplace registered" \
    "jq -e '.extraKnownMarketplaces.northraystudio.source.repo == \"northraystudio/maruda\"' '$PLS'"
  check "plugin: ref defaults to main" \
    "jq -e '.extraKnownMarketplaces.northraystudio.source.ref == \"main\"' '$PLS'"
  check "plugin: plugin enabled" \
    "jq -e '.enabledPlugins[\"maruda@northraystudio\"] == true' '$PLS'"
  check "plugin: hooks still written" "jq -e '.hooks.PreToolUse' '$PLS'"
  check "plugin: checklist reports it" "grep -q 'plugin:     registered' '$WORK/plugin.out'"
  check "plugin: next step is /plugin install" \
    "grep -q '/plugin install maruda@northraystudio' '$WORK/plugin.out'"

  # --plugin-ref pins a tag; marketplace sources cannot take a SHA.
  PLR="$WORK/pluginref"
  mkdir -p "$PLR"
  bash "$SETUP" --target "$PLR" --minimal --plugin --plugin-ref v0.1.0 >/dev/null 2>&1
  check "plugin: --plugin-ref pins the tag" \
    "jq -e '.extraKnownMarketplaces.northraystudio.source.ref == \"v0.1.0\"' '$PLR/.claude/settings.json'"

  # Merging into an existing settings.json must not drop what is there.
  PLM="$WORK/pluginmerge"
  mkdir -p "$PLM/.claude"
  printf '{"extraKnownMarketplaces":{"mine":{"source":{"source":"github","repo":"me/mine"}}},"enabledPlugins":{"other@mine":true},"permissions":{"allow":["Bash(ls:*)"]}}\n' \
    >"$PLM/.claude/settings.json"
  bash "$SETUP" --target "$PLM" --minimal --plugin >/dev/null 2>&1
  check "plugin: existing marketplace preserved" \
    "jq -e '.extraKnownMarketplaces.mine.source.repo == \"me/mine\"' '$PLM/.claude/settings.json'"
  check "plugin: existing enabledPlugins preserved" \
    "jq -e '.enabledPlugins[\"other@mine\"] == true' '$PLM/.claude/settings.json'"
  check "plugin: new entries added alongside" \
    "jq -e '.enabledPlugins[\"maruda@northraystudio\"] == true and .extraKnownMarketplaces.northraystudio != null' '$PLM/.claude/settings.json'"
  check "plugin: unrelated keys preserved" \
    "jq -e '.permissions.allow[0] == \"Bash(ls:*)\"' '$PLM/.claude/settings.json'"

  # Without the flag, neither key is ever written.
  check "plugin: absent unless requested" \
    "! jq -e '.extraKnownMarketplaces // .enabledPlugins' '$WORK/full/.claude/settings.json'"
fi
check "plugin: rejects --plugin with --with-skills" \
  "! bash '$SETUP' --target '$WORK/plugin' --minimal --plugin --with-skills >/dev/null 2>&1"

# ── 11. Legacy cycle rule is called out ──────
# The installer never deletes files it did not write; it must say so instead.
LG="$WORK/legacyrule"
mkdir -p "$LG/.claude/rules"
printf 'old cycle rule\n' >"$LG/.claude/rules/dev-skills-cycle.md"
bash "$SETUP" --target "$LG" --minimal >"$WORK/legacyrule.out" 2>&1
check "legacy: maruda-cycle.md installed"  "[[ -f '$LG/.claude/rules/maruda-cycle.md' ]]"
check "legacy: old file left untouched"    "grep -q 'old cycle rule' '$LG/.claude/rules/dev-skills-cycle.md'"
check "legacy: deletion is reported"       "grep -q 'legacy dev-skills-cycle.md still present' '$WORK/legacyrule.out'"

# ── 12. Auto-Factory guard (index vs base) ───
# The guard is the enforcement behind Auto-Factory: every limit it claims must
# be shown to refuse, and a change inside the limits must be shown to pass.
GUARD="$ROOT/harness/templates/github/maruda-auto-guard.sh"
GBASE="$WORK/guard-base"
gitq() { git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false "$@"; }
mkdir -p "$GBASE/src" "$GBASE/docs"
(
  cd "$GBASE" && git init -q -b main .
  printf 'hello\n' >README.md
  printf 'one\ntwo\n' >src/a.txt
  printf '#!/bin/sh\necho hi\n' >src/run.sh && chmod +x src/run.sh
  printf 'guide\n' >docs/guide.md
  ln -s README.md docs/link
  gitq add -A && gitq commit -q -m base
)
mkbin()  { printf 'a\000b\000c' >"$1"; }                          # real NUL bytes
mkwide() { head -c 60000 /dev/zero | tr '\000' 'x' >"$1"; }          # one 60 kB line of text
gcase() { # $1 description, $2 expected exit (0|1), $3 commands run inside a copy of the base repo,
          # [$4 env assignments], [$5 a pattern the guard's output must contain — the refusal must be for THIS reason]
  local dir="$WORK/guard-$((PASS + FAIL))" rc=0
  cp -R "$GBASE" "$dir"
  ( cd "$dir" && eval "$3" && git add -A ) >/dev/null 2>&1 || { bad "$1 (fixture setup failed)"; return; }
  ( cd "$dir" && env ${4:-} bash "$GUARD" HEAD ) >"$dir.out" 2>&1 || rc=$?
  if [[ "$rc" != "$2" ]]; then bad "$1 (exit $rc, wanted $2: $(tail -1 "$dir.out"))"
  elif [[ -n "${5:-}" ]] && ! grep -qE -- "$5" "$dir.out"; then bad "$1 (right exit, wrong reason: $(head -1 "$dir.out"))"
  elif [[ "$2" == "1" ]] && ! grep -v 'REFUSED' "$dir.out" | grep -q '^guard: .'; then bad "$1 (refused without a reason)"
  else ok "$1"; fi
}
gcase "guard: a small text change passes"              0 "printf 'three\n' >>src/a.txt; printf 'more\n' >>docs/guide.md"
gcase "guard: a new regular file passes"               0 "printf 'new\n' >src/b.txt"
gcase "guard: deleting a regular file passes"          0 "rm src/a.txt"
gcase "guard: editing an existing executable passes"   0 "printf 'echo more\n' >>src/run.sh"
gcase "guard: an empty change is refused"              1 "true"
gcase "guard: too many files is refused"               1 "for i in 1 2 3 4 5 6; do printf 'x\n' >src/f\$i.txt; done" "" "6 files changed"
gcase "guard: exactly the file limit passes"           0 "for i in 1 2 3 4 5; do printf 'x\n' >src/f\$i.txt; done"
gcase "guard: too many lines is refused"               1 "for i in \$(seq 1 201); do echo line\$i; done >src/big.txt" "" "201 lines added or deleted"
gcase "guard: exactly the line limit passes"           0 "for i in \$(seq 1 200); do echo line\$i; done >src/big.txt"
gcase "guard: one enormous line is refused"            1 "mkwide src/wide.txt" "" "the patch is [0-9]+ bytes"
gcase "guard: binary content is refused"               1 "mkbin src/blob.dat" "" "binary content"
gcase "guard: a new symlink is refused"                1 "ln -s a.txt src/alias" "" "mode 120000"
gcase "guard: deleting a symlink is refused"           1 "rm docs/link"
gcase "guard: a new executable is refused"             1 "printf '#!/bin/sh\n' >src/new.sh && chmod +x src/new.sh"
gcase "guard: an exec-bit change is refused"           1 "chmod +x src/a.txt" "" "file mode changed"
gcase "guard: a submodule entry is refused"            1 "mkdir -p vendor/lib && ( cd vendor/lib && git init -q -b main . && printf 'x\n' >f && gitq add -A && gitq commit -q -m sub )" "" "mode 160000"
gcase "guard: .github/ is protected"                   1 "mkdir -p .github/workflows && printf 'on: push\n' >.github/workflows/x.yml"
gcase "guard: .claude/ is protected"                   1 "mkdir -p .claude/rules && printf 'x\n' >.claude/rules/r.md"
gcase "guard: CLAUDE.md is protected"                  1 "printf 'x\n' >CLAUDE.md"
gcase "guard: a nested CLAUDE.md is protected"         1 "printf 'x\n' >src/CLAUDE.md"
gcase "guard: package.json is protected"               1 "printf '{}\n' >package.json"
gcase "guard: a lockfile is protected"                 1 "printf 'x\n' >pnpm-lock.yaml"
gcase "guard: requirements*.txt is protected"          1 "printf 'x\n' >requirements-dev.txt"
gcase "guard: .gitattributes is protected"             1 "printf '* text\n' >.gitattributes"
gcase "guard: a Dockerfile is protected"               1 "printf 'FROM scratch\n' >Dockerfile"
gcase "guard: migrations/ is protected"                1 "mkdir -p db/migrations && printf 'x\n' >db/migrations/001.sql"
gcase "guard: .env files are protected"                1 "printf 'A=1\n' >.env.local"
gcase "guard: .npmrc is protected"                     1 "printf 'registry=https://example.invalid\n' >.npmrc" "" "package source or toolchain"
gcase "guard: a toolchain pin is protected"            1 "printf 'nodejs 22\n' >.tool-versions" "" "package source or toolchain"
gcase "guard: a Makefile is protected"                 1 "printf 'test:\n\ttrue\n' >Makefile" "" "build or CI definition"
gcase "guard: another CI system's config is protected" 1 "mkdir -p .circleci && printf 'version: 2\n' >.circleci/config.yml" "" "another system"
gcase "guard: tsconfig.json is protected"              1 "printf '{}\n' >tsconfig.json" "" "lint, type-check, test"
gcase "guard: an eslint config is protected"           1 "printf 'export default []\n' >eslint.config.js" "" "lint, type-check, test"
gcase "guard: a test-runner config is protected"       1 "mkdir -p pkg && printf 'x\n' >pkg/vitest.config.ts" "" "lint, type-check, test"
gcase "guard: pytest's conftest.py is protected"       1 "mkdir -p tests && printf 'x = 1\n' >tests/conftest.py" "" "lint, type-check, test"
gcase "guard: a package manager dir is protected"      1 "mkdir -p .cargo && printf '[net]\n' >.cargo/config.toml" "" "package manager configuration"
gcase "guard: .mcp.json is protected"                  1 "printf '{}\n' >.mcp.json" "" "agent instructions or tools"
gcase "guard: .envrc is protected"                     1 "printf 'export A=1\n' >.envrc" "" "runs commands"
gcase "guard: lefthook script dirs are protected"    1 "mkdir -p .lefthook/pre-commit && printf 'x\n' >.lefthook/pre-commit/run.sh" "" "lefthook"
gcase "guard: any lefthook config name is protected"   1 "printf 'x\n' >lefthook.toml" "" "runs commands"
gcase "guard: another agent's config dir is protected" 1 "mkdir -p .cursor/rules && printf 'x\n' >.cursor/rules/a.mdc" "" "another agent"
gcase "guard: .cursorrules is protected"               1 "printf 'x\n' >.cursorrules" "" "agent instructions"
gcase "guard: a code-workspace file is protected"      1 "printf '{}\n' >dev.code-workspace" "" "editor tasks"
gcase "guard: editor tasks are protected"              1 "mkdir -p .vscode && printf '{}\n' >.vscode/tasks.json" "" "editor tasks"
gcase "guard: an auth path is protected"               1 "mkdir -p src/auth && printf 'x\n' >src/auth/session.txt"
gcase "guard: protected names ignore case"             1 "mkdir -p src/Billing && printf 'x\n' >src/Billing/Invoice.txt"
gcase "guard: renaming into a protected name is refused"  1 "git mv src/a.txt src/login_a.txt" "" "login_a.txt: protected"
gcase "guard: renaming out of a protected dir is refused" 1 "mkdir -p src/auth && printf 'x\n' >src/auth/k.txt && git add -A && gitq commit -q -m seed && git mv src/auth/k.txt src/k.txt" "" "src/auth/k.txt: protected"
gcase "guard: a project pattern protects a path"       1 "mkdir -p infra && printf 'x\n' >infra/main.tf" "MARUDA_AUTO_EXTRA_PROTECTED=infra/*"
gcase "guard: the same path passes without the pattern" 0 "mkdir -p infra && printf 'x\n' >infra/main.tf"
gcase "guard: a raised file limit is honoured"         0 "for i in 1 2 3 4 5 6; do printf 'x\n' >src/f\$i.txt; done" "MARUDA_AUTO_MAX_FILES=6"
check "guard: usage error without a base"              "! bash '$GUARD' >/dev/null 2>&1"
check "guard: an unknown base commit is a usage error" "( cd '$GBASE' && bash '$GUARD' 0000000000000000000000000000000000000000 >/dev/null 2>&1; [[ \$? -eq 2 ]] )"
check "guard: a non-numeric limit is a usage error"    "( cd '$GBASE' && MARUDA_AUTO_MAX_FILES=many bash '$GUARD' HEAD >/dev/null 2>&1; [[ \$? -eq 2 ]] )"

# ── 13. Auto-Factory workflow template (static contract) ───
AUTO_TPL="$ROOT/harness/templates/github/maruda-auto.yml"
# The job that runs the agent, cut out of the template by its two banner comments.
# A job's text is larger than awk's output buffer, so awk writes it in several parts:
# when `grep -q` exits on an early match, a later write kills awk with SIGPIPE, and
# pipefail failed a check that had matched (#92). Only that exit (141) is forgiven.
auto_job() { awk -v from="── $1 ──" -v to="── $2 ──" 'index($0, from) {on=1} index($0, to) {on=0} on' "$AUTO_TPL" || [[ $? -eq 141 ]]; }
check "auto: the only trigger is issues.labeled"          "[[ \"\$(awk '/^on:/{f=1;next} /^[a-z#]/{f=0} f' '$AUTO_TPL' | tr -d ' \n')\" == 'issues:types:[labeled]' ]]"
check "auto: no comment, schedule or dispatch trigger"    "! grep -qE '^[[:space:]]*(issue_comment|schedule|workflow_dispatch|pull_request_target|workflow_run):' '$AUTO_TPL'"
check "auto: top-level permissions are empty"             "grep -qxF 'permissions: {}' '$AUTO_TPL'"
check "auto: gate requires the auto label"               "auto_job gate implement | grep -qF \"if: github.event.label.name == 'auto'\""
check "auto: only auto runs share a concurrency group"     "grep -qF \"github.event.label.name == 'auto' && 'auto' || github.run_id\" '$AUTO_TPL'"
check "auto: the agent job has contents: read only"       "[[ \"\$(auto_job implement verify | awk '/^    permissions:/{f=1;next} f && /^      [a-z-]+:/{print; next} f{exit}' | tr -d ' ')\" == 'contents:read' ]]"
check "auto: the agent job never sees the App key"        "! auto_job implement verify | grep -q 'MARUDA_AUTO_APP_PRIVATE_KEY'"
check "auto: the verify job references no secret"         "! auto_job verify publish | grep -q 'secrets\\.'"
check "auto: only publish mints the App token"            "[[ \$(grep -c 'create-github-app-token@' '$AUTO_TPL') -eq 1 ]] && auto_job publish report | grep -q 'create-github-app-token@'"
check "auto: the agent runs only in implement"            "[[ \$(grep -c 'claude-code-action@' '$AUTO_TPL') -eq 1 ]] && auto_job implement verify | grep -q 'claude-code-action@'"
check "auto: every action is pinned to a commit SHA"      "! grep -E '^[[:space:]]*(- )?uses:' '$AUTO_TPL' | grep -vqE 'uses: [A-Za-z0-9_./-]+@[0-9a-f]{40} # v[0-9]'"
check "auto: the agent is confined to the job token"      "auto_job implement verify | grep -qF 'github_token: \${{ secrets.GITHUB_TOKEN }}'"
check "auto: the API key is scrubbed from subprocesses"   "auto_job implement verify | grep -qF 'CLAUDE_CODE_SUBPROCESS_ENV_SCRUB'"
check "auto: unlisted commands are denied, not asked"     "auto_job implement verify | grep -qF -- '--permission-mode dontAsk'"
check "auto: network tools are removed from the agent"    "auto_job implement verify | grep -q -- '--disallowedTools \"WebFetch,WebSearch'"
check "auto: turns and spend are capped"                  "auto_job implement verify | grep -q -- '--max-turns' && auto_job implement verify | grep -q -- '--max-budget-usd'"
check "auto: limits are set once, in the top-level env"   "[[ \$(grep -cE '^[[:space:]]+MARUDA_AUTO_MAX_(FILES|LINES|PATCH_BYTES): ' '$AUTO_TPL') -eq 3 ]]"
check "auto: nothing from the Issue is in the prompt"     "! awk '/^          prompt: \\|/{f=1;next} f && /^      - name:/{f=0} f' '$AUTO_TPL' | grep -q 'github\\.event\\.issue'"
check "auto: issue title/body appear only as env values" "! grep -E 'github\\.event\\.issue\\.(title|body)' '$AUTO_TPL' | grep -vqE '^[[:space:]]+[A-Z_]+: \\\$\\{\\{ github\\.event\\.issue\\.(title|body) \\}\\}\$'"
check "auto: the guard is copied before the patch is applied" "[[ \$(auto_job verify publish | grep -n 'cp .github/scripts/maruda-auto-guard.sh' | cut -d: -f1) -lt \$(auto_job verify publish | grep -n 'apply --index' | head -1 | cut -d: -f1) ]]"
check "auto: issue text reaches scripts only through env" "! grep -E '^[[:space:]]+(run:|[^#]*\\\$\\{\\{ *github\\.event\\.issue\\.(title|body))' '$AUTO_TPL' | grep -v '^[[:space:]]*[A-Z_]*: ' | grep -q 'github.event.issue.\\(title\\|body\\)'"
check "auto: the guard runs from the base, before tests"  "[[ \$(auto_job verify publish | grep -n 'maruda-auto-guard.sh\" \"\$BASE_SHA\"' | cut -d: -f1) -lt \$(auto_job verify publish | grep -n '{{AUTO_TEST_COMMANDS}}' | cut -d: -f1) ]]"
check "auto: publish pushes without force"                "! auto_job publish report | grep -qE 'push .*(--force|-f |\\+HEAD)'"
check "auto: agent-controlled names are never echoed raw" "! grep -qF 'cat \"\$out/dropped-empty-files.txt\"' '$AUTO_TPL'"
check "auto: the plugin is loaded from outside the workspace" "auto_job implement verify | grep -qF 'mv .maruda-plugin \"\$RUNNER_TEMP/maruda-plugin\"' && auto_job implement verify | grep -qF -- '--plugin-dir \${{ runner.temp }}/maruda-plugin'"
check "auto: new empty files never enter the patch"     "auto_job implement verify | grep -q 'dropped-empty-files.txt' && auto_job implement verify | grep -qF '! -s \"\$pristine/\$f\"'"
check "auto: the patch is built in a pristine clone"      "auto_job implement verify | grep -q 'clone -q --no-hardlinks --no-checkout' && auto_job implement verify | grep -q 'GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null'"
check "auto: no git command reads the agent's checkout"   "! auto_job implement verify | awk '/Collect what the agent left/{f=1} f' | grep -E '^[[:space:]]+(g|git) ' | grep -vqE '(git -c core.hooksPath=/dev/null clone|g\\(\\)|g (checkout|add|diff|ls-files) )'"
check "auto: the agent may not edit .git or the input"    "auto_job implement verify | grep -qF 'Edit(.git/**)' && auto_job implement verify | grep -qF 'Edit(.maruda-auto/in/**)'"
check "auto: agent text in the PR body is neutralised"    "auto_job publish report | grep -qF 'neutralise \"\$out/pr-body.md\"' && ! auto_job publish report | grep -qF 'cat \"\$out/pr-body.md\"'"
check "auto: agent text in the Issue comment is neutralised" "auto_job publish report | grep -qF 'neutralise \"\$out/plan.md\"' && ! grep -qF 'cat \"\$out/plan.md\"' '$AUTO_TPL'"
check "auto: agent text cannot carry a handoff marker"  "[[ \$(grep -cF \"'s/<!--/\\\\&lt;!--/g'\" '$AUTO_TPL') -eq 2 ]]"
check "auto: a guard refusal fails verify (pipefail, no || true)" "auto_job verify publish | awk '/Apply the patch and run the guard/{f=1} f && /- name: Run the project/{exit} f' | grep -q 'set -euo pipefail' && ! auto_job verify publish | awk '/Apply the patch and run the guard/{f=1} f && /- name: Run the project/{exit} f' | grep -q '|| true'"
check "auto: a recent edit by a non-writer stops the gate" "auto_job gate implement | grep -q 'lastEditedAt' && auto_job gate implement | grep -q 'recently edited by a non-writer'"
check "auto: git cannot write files through --output"   "auto_job implement verify | grep -qF 'Bash(git diff *--output*)'"
check "auto: a publish refusal reaches the Issue with its reason" "auto_job publish report | grep -q 'refuse \"the Issue title or body was edited after the label was added\"' && auto_job report zzz | grep -qF 'PUBLISH_REASON: \${{ needs.publish.outputs.reason }}'"
check "auto: publish re-checks the type labels"          "auto_job publish report | grep -q \"the Issue's type labels changed during the run\""
check "auto: the only closing reference is the workflow's" "[[ \$(grep -c \"Closes #%s\" '$AUTO_TPL') -eq 1 ]]"
check "auto: the report job runs whatever happened"       "auto_job report zzz | grep -qF 'if: always()'"
check "auto: no draft PR, the PR is labelled auto"        "auto_job publish report | grep -q -- '--label auto' && ! grep -q -- '--draft' '$AUTO_TPL'"
if command -v ruby >/dev/null 2>&1; then
  # Rendered with stand-in fragments, the template must be valid YAML with the five jobs.
  awk '$0 == "{{AUTO_TOOLCHAIN_STEPS}}" { print "      - name: toolchain"; print "        run: echo toolchain"; next }
       $0 == "{{AUTO_TEST_COMMANDS}}"   { print "          echo test"; next }
       { print }' "$AUTO_TPL" \
    | sed -e 's|{{INTEGRATION_BRANCH}}|main|' -e 's|{{AUTO_PLUGIN_REF_COMMENT}}||' -e 's|{{AUTO_PLUGIN_REF}}|maruda--v0.0.0|' -e 's|{{AUTO_PROJECT_TOOLS}}|Bash(npm test)|' -e 's|{{AUTO_CHECK_COMMANDS}}|npm test|' \
    >"$WORK/auto-rendered.yml"
  check "auto: renders to valid YAML"                     "ruby -ryaml -e 'YAML.load_file(ARGV[0])' '$WORK/auto-rendered.yml'"
  check "auto: has exactly the five jobs"                 "[[ \"\$(ruby -ryaml -e 'puts YAML.load_file(ARGV[0])[\"jobs\"].keys.join(\",\")' '$WORK/auto-rendered.yml')\" == 'gate,implement,verify,publish,report' ]]"
  check "auto: no placeholder is left after rendering"    "! grep -qE '(^|[^\\$])\\{\\{[A-Z_]+\\}\\}' '$WORK/auto-rendered.yml'"
  check "auto: every other job needs gate"                  "( for j in implement verify publish report; do ruby -ryaml -e 'y=YAML.load_file(ARGV[0]); n=Array(y[\"jobs\"][ARGV[1]][\"needs\"]); exit(n.include?(\"gate\") ? 0 : 1)' '$WORK/auto-rendered.yml' \$j || exit 1; done )"
fi

# ── 14. --auto-factory (opt-in install) ──────
AF="$WORK/af"; mkdir -p "$AF"
bash "$SETUP" --target "$AF" --langs typescript --pm npm --auto-factory >"$WORK/af.out" 2>&1
PLUGIN_VERSION="$(sed -n 's/^[[:space:]]*"version":[[:space:]]*"\([^"]*\)".*/\1/p' "$ROOT/.claude-plugin/plugin.json" | head -1)"
check "auto-factory: workflow written"                 "[[ -f '$AF/.github/workflows/maruda-auto.yml' ]]"
# Deprecated (docs/adr/0009): still installed, but every surface says so.
check "auto-factory: warns it is deprecated, names the alternative" "grep -qF 'warning: --auto-factory is deprecated (docs/adr/0009)' '$WORK/af.out' && grep -qF 'use maruda-office (coming soon)' '$WORK/af.out'"
check "auto-factory: status row says DEPRECATED"       "grep -q '^  auto-factory: written=.* DEPRECATED (docs/adr/0009; use maruda-office (coming soon))$' '$WORK/af.out'"
check "auto-factory: checklist leads with the deprecation" "grep -F 'Auto-Factory' '$AF/docs/harness-checklist.md' | head -1 | grep -qF 'Auto-Factory is **deprecated**'"
check "auto-factory: no deprecation warning without the flag" "[[ -s '$WORK/pragent.out' ]] && ! grep -q 'auto-factory is deprecated' '$WORK/pragent.out'"
check "auto-factory: guard written and executable"     "[[ -x '$AF/.github/scripts/maruda-auto-guard.sh' ]]"
check "auto-factory: guard is the template's"          "cmp -s '$ROOT/harness/templates/github/maruda-auto-guard.sh' '$AF/.github/scripts/maruda-auto-guard.sh'"
check "auto-factory: no placeholder left"              "! grep -qE '(^|[^\$])\{\{[A-Z_]+\}\}' '$AF/.github/workflows/maruda-auto.yml'"
check "auto-factory: plugin pinned to this release"    "grep -qE \"MARUDA_AUTO_PLUGIN_REF: \\\"(maruda--v$PLUGIN_VERSION|[0-9a-f]{40})\\\"( # maruda--v$PLUGIN_VERSION)?\\\$\" '$AF/.github/workflows/maruda-auto.yml'"
check "auto-factory: verify runs the project's tests"  "grep -qxF '          npm run test' '$AF/.github/workflows/maruda-auto.yml' && grep -qxF '          npm run typecheck' '$AF/.github/workflows/maruda-auto.yml'"
check "auto-factory: the agent may run those tests"    "grep -qF 'Bash(npm run test),Bash(npm run test *)' '$AF/.github/workflows/maruda-auto.yml'"
check "auto-factory: the agent is told the exact commands" "grep -qF 'MARUDA_AUTO_CHECK_COMMANDS: \"npm run lint;npm run typecheck;npm run test\"' '$AF/.github/workflows/maruda-auto.yml' && grep -qF 'in/commands.txt' '$AF/.github/workflows/maruda-auto.yml'"
check "auto-factory: own status row"                   "grep -q '^  auto-factory: written=2' '$WORK/af.out'"
check "auto-factory: checklist names the App and key"  "grep -q 'MARUDA_AUTO_APP_CLIENT_ID' '$AF/docs/harness-checklist.md' && grep -q 'ANTHROPIC_API_KEY' '$AF/docs/harness-checklist.md'"
check "auto-factory: checklist warns about protection" "grep -q 'do not use it without branch protection' '$AF/docs/harness-checklist.md'"
check "auto-factory: checklist names the labels"       "grep -q 'create the labels \`auto\`, \`bug\`, \`chore\`, \`docs\`, \`test\`' '$AF/docs/harness-checklist.md'"
check "auto-factory: checklist asks for secret-free PR CI" "grep -q 'passes no secrets to test steps' '$AF/docs/harness-checklist.md'"
check "auto-factory: no dependency cache in agent-run jobs" "! grep -qE '^[[:space:]]+(cache: (npm|pnpm|yarn|true)|enable-cache: true|no-cache: false)' '$AF/.github/workflows/maruda-auto.yml'"
mkdir -p "$WORK/af-bun"; bash "$SETUP" --target "$WORK/af-bun" --langs typescript --pm bun --no-ci --auto-factory >/dev/null 2>&1
check "auto-factory: setup-bun caching is off"         "grep -A2 'oven-sh/setup-bun@' '$WORK/af-bun/.github/workflows/maruda-auto.yml' | grep -qx '          no-cache: true'"
mkdir -p "$WORK/af-gopy"; bash "$SETUP" --target "$WORK/af-gopy" --langs go,python --python-pm uv --no-ci --auto-factory >/dev/null 2>&1
check "auto-factory: setup-go caching is off"          "grep -A3 'actions/setup-go@' '$WORK/af-gopy/.github/workflows/maruda-auto.yml' | grep -qx '          cache: false'"
check "auto-factory: setup-uv caching is off"          "grep -A2 'astral-sh/setup-uv@' '$WORK/af-gopy/.github/workflows/maruda-auto.yml' | grep -qx '          enable-cache: false'"
check "auto-factory: go is vetted, never built into the tree" "grep -qxF '          go vet ./...' '$WORK/af-gopy/.github/workflows/maruda-auto.yml' && ! grep -qF 'go build ./...' '$WORK/af-gopy/.github/workflows/maruda-auto.yml'"
if command -v ruby >/dev/null 2>&1; then
  check "auto-factory: installed workflow is valid YAML" "ruby -ryaml -e 'YAML.load_file(ARGV[0])' '$AF/.github/workflows/maruda-auto.yml'"
fi
check "auto-factory: off by default"                   "[[ ! -e '$WORK/full/.github/workflows/maruda-auto.yml' && ! -e '$WORK/full/.github/scripts/maruda-auto-guard.sh' ]]"
check "auto-factory: default status says disabled"     "grep -q '^  auto-factory: disabled' '$WORK/full.out'"
check "auto-factory: --minimal is refused"             "! bash '$SETUP' --target '$WORK/af-min' --minimal --auto-factory >/dev/null 2>&1"
mkdir -p "$WORK/af-noci"; bash "$SETUP" --target "$WORK/af-noci" --langs go --no-ci --auto-factory --plugin-ref maruda--v0.0.1 >/dev/null 2>&1
# A real, existing tag is pinned to the commit it points at (needs network; skipped offline)
if git ls-remote --tags https://github.com/northraystudio/maruda.git 'maruda--v0.5.1' >/dev/null 2>&1; then
  mkdir -p "$WORK/af-sha"; bash "$SETUP" --target "$WORK/af-sha" --langs go --no-ci --auto-factory --plugin-ref maruda--v0.5.1 >/dev/null 2>&1
  check "auto-factory: an existing tag is pinned to its commit" "grep -qxF '  MARUDA_AUTO_PLUGIN_REF: \"7d94df77e7c58bafdd8c502f716631cc837b1464\" # maruda--v0.5.1' '$WORK/af-sha/.github/workflows/maruda-auto.yml'"
fi
check "auto-factory: composes with --no-ci"            "[[ -f '$WORK/af-noci/.github/workflows/maruda-auto.yml' && ! -f '$WORK/af-noci/.github/workflows/ci.yml' ]]"
check "auto-factory: an explicit --plugin-ref wins"    "grep -qF 'MARUDA_AUTO_PLUGIN_REF: \"maruda--v0.0.1\"' '$WORK/af-noci/.github/workflows/maruda-auto.yml'"
check "auto-factory: go tests for a go project"        "grep -qxF '          go test ./...' '$WORK/af-noci/.github/workflows/maruda-auto.yml'"
printf 'local edit\n' >>"$AF/.github/workflows/maruda-auto.yml"
bash "$SETUP" --target "$AF" --langs typescript --pm npm --auto-factory >/dev/null 2>&1
check "auto-factory: a local edit is kept, not overwritten" "tail -1 '$AF/.github/workflows/maruda-auto.yml' | grep -qx 'local edit' && [[ -f '$AF/.github/workflows/maruda-auto.yml.new' ]]"

# ── 8b. Skills: one masking rule, two copies (#95) ──
# vulnerability-scan's Evidence hygiene and data-validation's sampling mask personal data the
# same way; each skill must work on its own, so the rows are kept in both and must not drift.
pii_rows() { grep -E '^\| (email|phone|name|address|ID number, token, card) \|' "$1"; }
VS_SKILL="$ROOT/skills/vulnerability-scan/SKILL.md"
DV_SKILL="$ROOT/skills/data-validation/SKILL.md"
check "skills: personal-data mask rows present"   "[[ \$(pii_rows '$VS_SKILL' | wc -l) -eq 5 ]]"
check "skills: personal-data mask rows identical" "diff <(pii_rows '$VS_SKILL') <(pii_rows '$DV_SKILL')"

# ── 8d. Skills: one unattended contract, three copies (#101) ──
# gh-issue-planner, gh-issue-resolver and gh-pr-reviewer each work on their own, so the
# --unattended contract is kept word for word in all three and must not drift. A caller
# (e.g. an orchestrator's adapter) reads the headers it defines.
contract_block() { sed -n '/^<!-- unattended-contract:begin -->$/,/^<!-- unattended-contract:end -->$/p' "$1"; }
PL_SKILL="$ROOT/skills/gh-issue-planner/SKILL.md"
RS_SKILL="$ROOT/skills/gh-issue-resolver/SKILL.md"
RV_SKILL="$ROOT/skills/gh-pr-reviewer/SKILL.md"
for f in "$PL_SKILL" "$RS_SKILL" "$RV_SKILL"; do
  n="$(basename "$(dirname "$f")")"
  check "unattended: $n has the contract block once" "[[ \$(grep -c '^<!-- unattended-contract:begin -->\$' '$f') -eq 1 && \$(grep -c '^<!-- unattended-contract:end -->\$' '$f') -eq 1 ]]"
  check "unattended: $n contract names CONTRACT: 1"   "contract_block '$f' | grep -qF 'CONTRACT: 1'"
  check "unattended: $n defines --unattended"         "grep -qF '## Unattended mode: \`--unattended <in-dir> <out-dir>\`' '$f'"
done
check "unattended: contract identical (planner, resolver)" "diff <(contract_block '$PL_SKILL') <(contract_block '$RS_SKILL')"
check "unattended: contract identical (planner, reviewer)" "diff <(contract_block '$PL_SKILL') <(contract_block '$RV_SKILL')"
check "unattended: planner header leads with marker + CONTRACT" "grep -A1 -xF '<!-- gh-issue-planner:unattended-result -->' '$PL_SKILL' | grep -qx 'CONTRACT: 1'"
check "unattended: resolver header leads with marker + CONTRACT" "grep -A1 -F '<!-- gh-issue-resolver:unattended-result -->' '$RS_SKILL' | grep -q '^ *CONTRACT: 1\$'"
check "unattended: reviewer header adds CONTRACT and HEAD" "sed -n '/^## Unattended mode/,\$p' '$RV_SKILL' | grep -A1 -xF '<!-- gh-pr-reviewer:result -->' | grep -qx 'CONTRACT: 1' && sed -n '/^## Unattended mode/,\$p' '$RV_SKILL' | grep -qx 'HEAD: <full sha of HEAD>'"
# Auto-Factory (deprecated, removed in #107) still runs the --auto mode; it must stay until then.
check "unattended: --auto kept in planner and resolver" "grep -qF '## Unattended mode: \`--auto <in-dir> <out-dir>\`' '$PL_SKILL' && grep -qF '## Unattended mode: \`--auto <in-dir> <out-dir>\`' '$RS_SKILL'"

# ── 9. Arg validation ────────────────────────
check "args: no flags fails"       "! bash '$SETUP' --target '$WORK' >/dev/null 2>&1"
check "args: bad lang fails"       "! bash '$SETUP' --target '$WORK' --langs rust >/dev/null 2>&1"

echo
echo "passed=$PASS failed=$FAIL"
[[ "$FAIL" == "0" ]]
