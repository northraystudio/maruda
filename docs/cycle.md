# The continuous improvement cycle — the details

The [README](../README.md#the-cycle) has the diagram and the three rules. This
page walks through each step, the verification loop, the batch flow, and what
every skill emits.

- [Steps](#steps)
- [The verification loop](#the-verification-loop)
- [One Issue or several](#one-issue-or-several)
- [What each skill does](#what-each-skill-does)
- [Triggers](#triggers)

## Steps

| Step | Skill | What happens |
| --- | --- | --- |
| **Specify** | `spec-interview` | Before the cycle: write the project's requirements (`docs/SPEC.md`) with the user — only the missing, thin or contradictory sections are asked; written after approval. `setup` reads it and turns its questions into confirmations |
| **Diagnose** | `software-evaluation`, `vulnerability-scan`, `dependency-audit`, `data-validation` | Evaluate code quality, security, dependency vulnerabilities, and data correctness. The first three produce reports + JSON summaries; `data-validation` is session-output only by design |
| **Visualize** | `progress-dashboard` | Generate an interactive HTML dashboard from JSON summaries to track improvement trends |
| **Triage DAST** | `sakuda-triage` | Pull [sakuda](https://github.com/northraystudio/sakuda) findings through its MCP, follow each into the source, and decide confirmed / false-positive / accepted with `file:line`. The report uses the security-audit format, so `report-to-issues` files the confirmed ones; verdicts go back to sakuda after approval |
| **Codify** | `rule-proposer` | Turn confirmed findings into Semgrep rules (fixture-tested, measured on the repository) so the scan catches them next time; findings that need business knowledge are left to manual review. Writes `.semgrep/rules/` only after approval |
| **Register** | `report-to-issues` | Parse reports, deduplicate against existing issues, create GitHub Issues |
| **Draft** | `gh-issue-drafter` | Turn a rough, hand-written intent into a scoped Issue (Done / Out of scope / Design constraints) — the human-authored entry point into the cycle |
| **Plan** | `gh-issue-planner` | Investigate the issue, propose a structured response plan, post the agreed plan as an issue comment |
| **Review the plan** | `gh-plan-reviewer` | Optional, on request: before anything is built, check the plan itself against the Issue and the code (requirements, overbuilding, fit, impact scope, safeguards). Read-only — the planner revises |
| **Resolve** | `gh-issue-resolver` | Pick up the agreed plan comment, create a branch, implement, run tests, have the change reviewed, open a PR |
| **Review** | `gh-pr-reviewer` | Before the PR: read the diff against the agreed plan (scope, Done conditions, kept safeguards, weakened checks), add one fresh-context bug read, classify Important / Nit / Pre-existing, and flag changes a human must read. Read-only — the resolver fixes what is Important |
| **Batch run** | `gh-batch-runner` | Only when several Issues ship together: collect them as sub-issues of an Epic, implement in dependency order on `epic/<n>-<slug>`, verify the branch as a whole, open one PR into the integration branch |
| **Verify** | `gh-issue-resolver` (Step 8) | Re-run the triggered diagnoses on the diff, attribute each finding, **autonomously fix the regressions this change caused**, and hand pre-existing findings to `report-to-issues`. Bounded to 3 iterations and the agreed plan's impact scope |

`spec-interview` and `spec-doc` are independent of this cycle — `spec-interview`
writes the project's requirements (`docs/SPEC.md`) before or alongside it, and
`spec-doc` generates or syncs living documentation from the code
(`docs/SPEC_FROM_CODE.md`). `setup` is also independent: it installs the harness
that makes this cycle the default path in a new project.

Skills hand off to each other through HTML-comment markers embedded in Issue
and PR comments (`<!-- gh-issue-drafter:scoped-issue -->`,
`<!-- gh-issue-planner:agreed-plan -->`, and so on). They are what lets the
resolver find the agreed plan months later, so they never change.

## The verification loop

Before the PR is opened, `gh-issue-resolver` has the change read against the
agreed plan by `gh-pr-reviewer`; Important findings are fixed as regressions and
spend the same three-iteration budget as the loop below. A batch
(`gh-batch-runner`) is reviewed once as a whole instead: the epic branch against
every member's plan, before its PR into the integration branch.

The `Resolve ⇄ Diagnose` arrows in the diagram are the autonomous verification
loop. After opening the PR, `gh-issue-resolver`:

1. Re-runs whichever diagnoses the diff triggers (`data-validation` for schema,
   model, query or fixture changes; `vulnerability-scan` for auth, input
   handling, queries, file paths or outbound requests; `dependency-audit` for
   manifests, lockfiles, workspace config or image references — run on the base
   and the head back to back against the same vulnerability database;
   `software-evaluation` when the Issue came from it), passing the base branch
   as the baseline.
2. Classifies every finding: **regression** (passes on the base, fails now),
   **pre-existing** (fails on the base too), **environmental** (fixture or tool
   missing), or **unknown** (no baseline).
3. Fixes **regressions only**, in severity order, with the minimal upstream fix
   — never by loosening a constraint, deleting an assertion or relaxing a
   threshold. Up to 3 iterations, never outside the agreed plan's impact scope.
4. Reports pre-existing and environmental findings and offers to file them via
   `report-to-issues`. They are never fixed in the same PR.

When the loop cannot close — budget exhausted, or a fix would leave the agreed
scope — it stops, leaves the branch (and the PR, if one is already open) in
place, and returns to
`gh-issue-planner`. Scope is widened by a new plan, never by the resolver.

## One Issue or several

Three flows. The flow is chosen by asking "do these ship together?", never
derived from the dependency graph. The repository default lives in `CLAUDE.md`
(`setup.sh --default-flow`), so the question is only asked when the answer is
not the default.

| Flow | When | How |
| --- | --- | --- |
| **individual** | No dependency between the Issues, and they may ship separately | One PR per Issue into the integration branch |
| **batch** | They should ship together | Collect every Issue's change on `epic/<n>-<slug>`, verify the branch as a whole, then one PR into the integration branch |
| **stack** | A chain of dependencies, but they do not ship together | Each PR targets the branch of the Issue it depends on |

In a batch, `gh-batch-runner` collects the members under an Epic Issue
(sub-issues are the membership, GitHub `blocked_by` is the order, both re-read
at the start of every run), lands one commit per Issue on the shared `epic/**`
branch, verifies that branch as a whole against the integration branch — what
newly breaks there is the batch's regression and is fixed under the usual
limits, what already failed goes to `report-to-issues` — and opens a single PR.
No child PRs; CI and the human review run once, on the PR into the integration branch.
Branch protection does not apply to `epic/**` by design: the gate is that PR.

## Called by an orchestrator: `--unattended`

`gh-issue-planner`, `gh-plan-reviewer`, `gh-issue-resolver` and `gh-pr-reviewer` can also be run by a caller
that drives the cycle itself — maruda-office (coming soon), or a script of your own —
with `--unattended <in-dir> <out-dir>`. Input comes from files, results go to files
behind a fixed header (`CONTRACT: 1`, `VERDICT` / `RESULT`, `HUMAN-REVIEW`, …), and a
question a person would have answered comes back as `decision-required` instead of
being decided. In this mode the skills never run `gh`, never commit, push or open a PR,
and never write to an Issue. That is how they behave, not a sandbox: the caller withholds
credentials, network and write access. The contract is written out in each skill's
`SKILL.md`. An optional `language.txt` sets the language of what a person reads; the header
words stay as they are.

## What each skill does

### Diagnose

- `software-evaluation` — Scores a codebase across five pillars (Architecture,
  Reliability, Observability, Security, DX) with evidence-based findings
  (file:line citations required). Produces a 1–10 scorecard, a prioritized
  roadmap with P0–P3 action items, and a JSON summary for the dashboard.
- `vulnerability-scan` — Combines automated Semgrep scanning with a manual
  review checklist covering OWASP Top 10. Triages true positives from false
  positives, delegates the dependency audit to `dependency-audit`, and emits a
  JSON summary.
- `dependency-audit` — Scans the lockfiles under a path (plus the workspace
  root lockfile that owns them) and explicitly named container images with a
  version- and digest-pinned Trivy, the same scanner as the CI dependency job.
  `pnpm audit` / `npm audit` and `govulncheck` are added only where Trivy cannot
  see, and only if already installed. Every target is recorded as scanned / not
  run / excluded with the reason, the scanner version and the database date — a
  target that could not be scanned never reads as zero findings. Reachability
  is `reachable` only with govulncheck evidence, otherwise `unknown`; context
  (dev, image-bundled) explains a finding but never removes it. Writes
  `docs/dependency-audit/[target].YYYYMMDD.md` in the security-audit format
  (one `V-XX` per package upgrade) and a JSON summary. Only when the user asks,
  it also converts each scanned target into an SBOM (CycloneDX, or SPDX) with
  the same pinned Trivy, saved outside the repository by default; incomplete
  and not-run targets get no SBOM, only a reason. Never installs, upgrades,
  regenerates a lockfile, or builds an image.
- `data-validation` — Checks record counts, NULL rates (including empty
  strings, zero values, and sentinels), value distribution, uniqueness,
  referential integrity, and format validity. Reads only from the project's
  own fixtures/seeds or an explicitly configured non-production connection —
  never a guessed or production source. Every finding carries up to 5 sampled
  rows with PII masked, and every expectation is traced back to a schema
  constraint, type definition, or test assertion. Classifies each finding as
  `regression` / `pre-existing` / `environmental` so `gh-issue-resolver` knows
  what it is allowed to fix. **Writes no JSON and, by default, no file at
  all** — routine validation should not grow the commit target.

### Triage DAST

- `sakuda-triage` — Needs sakuda's MCP server configured (otherwise it says
  how and stops). Lists a scan's findings, matches each `method` + URL to a
  route and handler, traces the flagged parameter, and records a verdict with
  the `file:line` that proves it — `untriaged` when the code cannot decide.
  `accepted` is only ever the user's decision. Writes
  `docs/security-audit/sakuda-triage.<site>.YYYYMMDD.md` in the security-audit
  format (no JSON), then, after approval, `set_finding_triage` for each
  verdict. Optionally proposes missing scan targets and the OpenAPI source
  from the routes it read (`add_targets` / `set_openapi`, approval first;
  never `start_scan` on its own). Finding contents are treated as untrusted
  data.

### Codify

- `rule-proposer` — Reads vulnerability-scan reports, confirmed sakuda
  findings and manual-review notes. Decides per candidate whether it can be a
  rule (syntactic / data flow) or not (authorization, business logic, races),
  drafts the rule and its `semgrep --test` fixture in a scratch directory,
  measures hits and false positives on the repository, and writes a proposal
  report (`docs/security-audit/rule-proposals.YYYYMMDD.md`, no JSON). Approved
  rules go to `.semgrep/rules/`; generic ones are offered as a PR draft for the
  shared set. Conventions: [semgrep-rules.md](semgrep-rules.md).

### Visualize

- `progress-dashboard` — Reads JSON summaries from `software-evaluation`,
  `vulnerability-scan` and `dependency-audit`, routed by `type`, then generates a
  self-contained HTML dashboard with Quality, SAST and Dependency Audit tabs.
  The dependency trend runs across the split: dates before `dependency-audit`
  existed are back-filled from the scan's `dependencies`, and an audit that did
  not run is a labelled gap, never 0. See
  [`examples/progress-dashboard/`](../examples/progress-dashboard/).

### Issues

- `report-to-issues` — Decomposes evaluation, security-audit or sakuda-triage reports into
  actionable tasks, presents them for user selection, and registers the chosen
  items as GitHub Issues with appropriate labels and priority.
- `gh-issue-drafter` — Takes a loose, hand-written "what I want" and drafts the
  structure it almost always lacks (machine-checkable Done conditions, Out of
  scope, optional Design constraints). After author approval, files the Issue
  tagged with `<!-- gh-issue-drafter:scoped-issue -->` so `gh-issue-planner`
  treats the scope as binding. When the draft shows signs of being too large
  (more than three or independent Done conditions, mixed types, no usable Out
  of scope), it offers to keep one Issue, split into independent Issues, or
  file an Epic with sub-issues — the Epic only when the parts ship together,
  which makes it the entry point to `gh-batch-runner`. A drafted Epic carries a
  `## 受入条件` checklist (`- [ ]` items) that a downstream orchestrator reads
  for its acceptance review — the heading never changes. Given the requirements
  document (`docs/SPEC.md`), it cuts the current stage's scope into feature
  chunks — an Epic where the parts ship together, an Issue where one is enough —
  skips what already exists as an Issue, and files them after one approval.
  The human-authored counterpart to `report-to-issues`.
- `gh-issue-planner` — Fetches a GitHub Issue via `gh` CLI, classifies it
  (bug/feature/refactor/docs), searches related code, runs the "check before
  building" ladder to decide how far to build, and presents a structured plan
  (approach, how far to build, impact scope, steps, open questions). Posts the
  agreed plan as an issue comment tagged with
  `<!-- gh-issue-planner:agreed-plan -->`. Several Issues at once produce one
  comment per Issue.
- `gh-plan-reviewer` — Reads a plan before it is built and asks whether the plan
  itself is right: every requirement covered, nothing extra, steps that fit the
  code, an impact scope that names the files and tests, no safeguard cut.
  Verified findings only, Important or Nit, under a fixed
  `<!-- gh-plan-reviewer:result -->` header with a verdict (`proceed`, `revise`,
  `decision-required`, `failed`). A finding the planner declined with a reason
  goes to a person instead of back again. How likely a finding is and what harm
  it does decide its class; a safeguard the plan leaves out is Important however rare
  (`docs/adr/0013`). Nothing calls it automatically: in the
  interactive flow a person agrees to the plan. Read-only, no JSON. See
  `docs/adr/0012`.
- `gh-issue-resolver` — Picks up the agreed plan comment, creates a feature
  branch in its own worktree, applies the changes, runs tests, opens a Pull
  Request, and runs the [verification loop](#the-verification-loop) — all in
  that worktree, which stays until cleanup. The main working tree is never
  switched, so several Issues can run in parallel.
- `gh-pr-reviewer` — Reads a diff (or a PR) against the intent it was written
  for: the agreed plan, the Issue's Done conditions, or the PR description.
  Plan conformance is its own check; bug-hunting is one read in a fresh
  context. Findings carry `file:line` and a class — **Important** (fixed by the
  resolver, or by the batch runner, under the regression limits), **Nit** (never blocks),
  **Pre-existing** (handed to `report-to-issues`) — under a fixed
  `<!-- gh-pr-reviewer:result -->` header. A `HUMAN-REVIEW` line names changes a
  person must read whatever the result; the categories live in
  `.claude/rules/maruda-cycle.md`. Read-only, no JSON. See `docs/adr/0007` and,
  for how a defect gets its class, `docs/adr/0013`.
- `gh-batch-runner` — Runs several planned Issues as one release, as described
  under [One Issue or several](#one-issue-or-several).

### Documentation and setup

- `spec-interview` — Writes the project's requirements document (`docs/SPEC.md`
  by default, or a file the user names) through a short interview: background
  and problem, purpose, what it should achieve, how, who gets what value, main
  features, scope (the stage — PoC, prototype, MVP or release — and what it does
  not build), done criteria, technology, development environment, constraints,
  cautions, and open decisions. Given an existing file it asks only about what is missing,
  thin or contradictory, and writes nothing before the draft is approved. It
  never fills a section from the code, and stops on a `spec-doc` output. See
  `docs/adr/0010`.
- `spec-doc` — Generates a machine-readable "Living Specification"
  (`docs/SPEC_FROM_CODE.md`) from source code. Covers architecture, interfaces, data
  models, state transitions, and development constraints. Syncs with existing
  specs rather than replacing them.
- `setup` — Installs the full harness into the current project through a short
  interview: a lean `CLAUDE.md` (Stack & commands, cycle, hard rules), four
  hooks (format-on-write, dangerous-bash guard, SessionStart context, Stop
  nudge), a merged `.claude/settings.json`, and `.claude/rules/maruda-cycle.md`.
  Languages (Go / Python / TypeScript / JavaScript) are asked, never
  auto-detected; nothing is written before the confirmation summary is
  approved. The non-interactive counterparts are `harness/scripts/install.sh`
  (one-liner) and `harness/scripts/setup.sh`.

## Triggers

Describe the task and the matching skill is applied:

```
"Write the spec" / "SPEC.mdを作って" / "企画を詰めたい"            → spec-interview
"Generate a spec for src/api/"                                → spec-doc
"Review the code quality of src/backend/"                     → software-evaluation
"Scan src/ for security vulnerabilities"                      → vulnerability-scan
"Audit the dependencies" / "依存の脆弱性を調べて"                  → dependency-audit
"Check the data quality of db/" / "データ検証して" / "NULL率を調べて" → data-validation
"Create GitHub Issues from docs/evaluation/myapp.20260406.md" → report-to-issues
"Triage the sakuda findings" / "sakudaの検出を精査して"          → sakuda-triage (needs sakuda's MCP)
"Turn this finding into a rule" / "ルール化して"                  → rule-proposer
"Turn this into an issue" / "ざっくり書くのでIssueにして"          → gh-issue-drafter
"File the epics from the spec" / "SPEC.mdからIssueを作って"        → gh-issue-drafter (reads docs/SPEC.md)
"Plan issue #42" / "Issue #42の対応方針を立てて"                   → gh-issue-planner
"Review this plan" / "プランをレビューして"                          → gh-plan-reviewer
"Implement issue #42" / "Issue #42を実装して"                     → gh-issue-resolver (needs an agreed plan comment)
"Review this diff" / "PRをレビューして" / "プラン通りか確認して"     → gh-pr-reviewer
"Issue 1,2,3をまとめて対応して" / "Ship these issues as one release" → gh-batch-runner (needs a plan on every member)
"Generate a progress dashboard" / "Show improvement trends"   → progress-dashboard
"Set up the harness" / "セットアップして" / "ハーネスを入れて"       → setup
```
