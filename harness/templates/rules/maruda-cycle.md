# Continuous improvement cycle — rules & conventions

## Cycle

- Diagnosis skills (`software-evaluation`, `vulnerability-scan`,
  `dependency-audit`, `data-validation`) produce evidence; they never silently
  rewrite the codebase.
- Implementation requires an agreed plan comment from `gh-issue-planner`
  (`<!-- gh-issue-planner:agreed-plan -->`). Do not widen scope beyond it.
  The one exception is a run of the Auto-Factory workflow
  (`.github/workflows/maruda-auto.yml`, only where a project installed it): a
  write-access user's `auto` label lets a small, low-risk Issue be planned and
  implemented unattended, inside limits the workflow enforces on the real diff.
  The limits live in that workflow's `env:`, not here. The
  `<!-- gh-issue-planner:auto-approved -->` comment it leaves is a record for
  people, not an approval anything else may act on — outside that workflow,
  only `agreed-plan` starts an implementation.
- `gh-issue-resolver` may fix **regression** findings only, ≤3 iterations,
  within the plan's impact scope. Pre-existing findings → `report-to-issues`
  after user approval — never fixed in the same PR.
- **Review before the PR.** `gh-issue-resolver` has its change read against the
  agreed plan (`gh-pr-reviewer`) before it opens the PR. What the review calls
  Important is fixed under the same limits as any regression; what it calls
  Pre-existing goes to `report-to-issues`. A review is a reason to fix or to look
  closer — never evidence that a change is safe. A batch is read
  once as a whole — the epic branch against every member's plan — before its PR
  into the integration branch, not per Issue.
- Never relax tests, types, or thresholds to greenwash a check.
- **Check before building** — before writing code, check in this order and
  stop at the first item that is enough: needed at all → already in this
  codebase → standard library → platform feature → installed dependency → one
  line → smallest thing that works. The agreed plan records where it stopped.
- However little is built, never cut security boundaries, data-loss
  protection, authorization, input validation, error handling, or
  accessibility. Strength is `full` by default;
  a project that changes it says so in CLAUDE.md.
- Living docs anytime: `/maruda:spec-doc`. Trends: `/maruda:progress-dashboard`.

## Changes a human must read

Most changes are checked by machines and read by an agent before anyone looks.
These are the ones a person reads anyway, whoever wrote them and however small
the diff. Judge by **what the change does, not by the file's name or path** — an
authorization check lives wherever it was written.

- **Authentication and authorization** — login, sessions, tokens, permission
  checks, anything that decides who may do what.
- **Money** — billing, payment, pricing, quotas that cost.
- **Secrets and cryptography** — keys, credentials, signing, encryption, how
  secrets are loaded or logged.
- **Personal data** — collection, storage, export, deletion, masking.
- **Data migration and destructive operations** — schema changes, backfills,
  bulk deletes, anything not undone by reverting the commit.
- **The checks themselves** — CI workflows, hooks, harness and scanner
  configuration, branch protection, test or lint thresholds.
- **Dependencies** — a new dependency, a version change, a lockfile rewrite.

`gh-pr-reviewer` reports a change that falls here (`HUMAN-REVIEW:`) and
`gh-issue-resolver` — or `gh-batch-runner`, for a batch — puts it at the top of
the PR. It never blocks the work — it
says where the person who merges must look. A project adds its own categories
here; there is no separate path list to keep up to date.

## Flow — one Issue or several

Three flows. The flow is **not** derived from the dependency graph: ask "do these
ship together?" and let the answer decide. The repository default lives in
CLAUDE.md, so the question is only asked when the answer is not the default.

| Flow | When | How |
|------|------|-----|
| **individual** | No dependency between the Issues, and they may ship separately | One PR per Issue into the integration branch |
| **batch** | They should ship together | Collect every Issue's change on `epic/<n>-<slug>`, verify the branch as a whole, then one PR into the integration branch |
| **stack** | A chain of dependencies, but they do not ship together | Each PR targets the branch of the Issue it depends on |

- **Dependencies are recorded on the Issue, not in a plan.** Use GitHub's
  `blocked_by` (`gh api repos/{owner}/{repo}/issues/{n}/dependencies/blocked_by`)
  and sub-issues as the source of truth; they can be added or corrected at any
  time, not only while planning. Batch and stack flows **re-read the current
  state when they start**. A dependency discovered mid-implementation is recorded
  on the Issue first — then continue, or stop if it changes the flow.
- **batch membership is an Epic Issue** holding its members as sub-issues, on the
  branch `epic/<n>-<slug>`. The Epic is generated, not hand-written.
- **No child PRs inside a batch.** Each Issue lands as its own commit
  (`<type>(#<n>): ...`), plus fix commits when verification or the review asks
  for one; CI and the human review run once, on the PR into the integration
  branch.
- **Verify twice in a batch**: per Issue as usual, then the whole `epic/**`
  branch before opening the integration PR.
- **Batch regressions are measured against the integration branch.** What newly
  breaks relative to it is the batch's regression and is fixed under the usual
  resolver limits; what already failed on the integration branch goes to
  `report-to-issues` — never fixed in the same PR.
- Branch protection does not apply to `epic/**`. That is expected: the gate is
  the PR into the integration branch, which must pass CI and review.

## Conventions

- Branch names: `<type>/<issue-number>-<summary>` (e.g. `feat/42-user-auth`);
  a batch's integration branch is `epic/<epic-issue-number>-<summary>`.
- Record requirement and design decisions ("why we chose X") as ADRs in
  `docs/adr/NNNN-<slug>.md` (Context / Decision / Consequences), committed
  and reviewed via PR. Small, issue-scoped decisions stay in the
  `gh-issue-planner` agreed-plan comment; agent auto-memory is for
  personal working preferences only, never for project decisions.
- Security-scan false positives: allowlist the smallest unit (exact value /
  rule id, `# nosemgrep: <rule-id>` with a reason) — never a whole file or
  directory, and never by weakening the gate.
- Supply chain: pin tool and action versions in CI (no `@latest`).
