# maruda

**AI with a harness.** Claude Code skills for code quality, security audits,
living docs and GitHub-Issue-driven implementation — plus the hooks, rules and
CI gates that make the *environment* enforce quality, not the prompt.

maruda does not assume a person reads every line an agent writes. It hands the
agent the implementation, the verification and the first review, puts what must
be enforced into CI, and draws the line where a person still decides.

日本語版は [README.ja.md](README.ja.md) にあります。

## Quick start

In Claude Code, two commands:

```
/plugin marketplace add northraystudio/maruda
/plugin install maruda@northraystudio
```

**Build something.** Describe what you want; the Issue, the plan and the PR follow:

```
/maruda:gh-issue-drafter add rate limiting to the login endpoint
/maruda:gh-issue-planner #42      # investigates, posts the agreed plan on the Issue
/maruda:gh-issue-resolver #42     # branch → implement → tests → PR → verify
```

**Check the code.** Quality and security reports land in `docs/`, and the
dashboard shows how the numbers move over time:

```
/maruda:software-evaluation src/
/maruda:vulnerability-scan src/
/maruda:progress-dashboard
```

**Tips.** Plain language works too, in English or Japanese — and across several Issues you can combine it with Claude Code's own `/goal` command (part of Claude Code, not of maruda):

| Say | What runs |
| --- | --- |
| "Implement Issue #1" / 「Issue #1 を実装して」 | `gh-issue-resolver` on that Issue |
| "Plan Issues #1 to #5" / 「Issue #1 から #5 を計画して」 | `gh-issue-planner` investigates once and posts one plan per Issue |
| "Ship Issues #1 to #5 together" / 「Issue #1 から #5 をまとめて対応して」 | `gh-batch-runner`: one `epic/**` branch, one commit per Issue, one PR |
| `/goal PRs are open for Issues #1 to #5` | Claude Code's built-in [`/goal`](https://code.claude.com/docs/en/goal) keeps the same session working until the condition is met. Write a condition the output can prove. It does not change the permission mode, and a skill that asks for approval (e.g. before posting a plan) may still stop for you. `/goal clear` to stop |

To make this the default way of working in the project — `CLAUDE.md`, hooks,
rules, CI gates — run `/maruda:setup`. It asks a few questions and writes
nothing until you approve.

Not on Claude Code? The same skills install without a namespace:

```bash
npx skills add northraystudio/maruda --skill '*' --agent claude-code -y --copy
```

## Table of contents

- [What you get](#what-you-get)
- [The cycle](#the-cycle)
- [maruda and maruda-office](#maruda-and-maruda-office)
- [Install](#install)
  - [By use case](#by-use-case)
  - [Full harness](#full-harness)
  - [Skills only](#skills-only)
  - [Update](#update)
- [Usage](#usage)
- [Examples](#examples)
- [More](#more)
- [License](#license)

## What you get

Seventeen skills. The diagnostic and review ones are read-only — they produce evidence and
never edit code or data.

| Skill | What it does |
| --- | --- |
| [software-evaluation](skills/software-evaluation/SKILL.md) | Scores code quality on five pillars (Architecture, Reliability, Observability, Security, DX) with a 1–10 scorecard and a roadmap |
| [vulnerability-scan](skills/vulnerability-scan/SKILL.md) | OWASP-based security audit with Semgrep; severity-rated findings with remediation |
| [dependency-audit](skills/dependency-audit/SKILL.md) | Known vulnerabilities in lockfiles and named container images with a pinned Trivy; states what was scanned and marks what could not be as "not run", never as zero |
| [data-validation](skills/data-validation/SKILL.md) | Checks counts, NULL rates, distribution, uniqueness, referential integrity and formats on your own fixtures or a configured non-production source |
| [spec-interview](skills/spec-interview/SKILL.md) | Writes the project's requirements (`docs/SPEC.md`) with you — asks only about what is missing, thin or contradictory, writes after approval |
| [spec-doc](skills/spec-doc/SKILL.md) | Generates or syncs a living specification from source (`docs/SPEC_FROM_CODE.md`) so docs stop drifting |
| [progress-dashboard](skills/progress-dashboard/SKILL.md) | HTML dashboard of quality, SAST and dependency-audit trends, one tab each |
| [report-to-issues](skills/report-to-issues/SKILL.md) | Turns evaluation and audit reports into GitHub Issues, interactively |
| [sakuda-triage](skills/sakuda-triage/SKILL.md) | Checks [sakuda](https://github.com/northraystudio/sakuda) (DAST) findings against the source via its MCP: confirmed / false-positive / accepted with `file:line`, written back to sakuda after approval |
| [rule-proposer](skills/rule-proposer/SKILL.md) | Turns confirmed findings into Semgrep rules with tested fixtures — or says why a finding cannot be a rule; writes only after approval |
| [gh-issue-drafter](skills/gh-issue-drafter/SKILL.md) | Turns a rough idea into a scoped Issue (Done / Out of scope / Design constraints); splits or files an Epic when it is too big; files the current stage of `docs/SPEC.md` as Epics and Issues |
| [gh-issue-planner](skills/gh-issue-planner/SKILL.md) | Investigates an Issue and posts an agreed plan as a comment |
| [gh-plan-reviewer](skills/gh-plan-reviewer/SKILL.md) | On request, checks a plan against the Issue and the code before anything is built — missed requirements, overbuilding, wrong assumptions, files left out of the impact scope, cut safeguards; Important / Nit and a verdict |
| [gh-issue-resolver](skills/gh-issue-resolver/SKILL.md) | Implements the agreed plan on a branch, has the change reviewed, opens a PR, re-runs the diagnosis and fixes only the regressions it caused |
| [gh-pr-reviewer](skills/gh-pr-reviewer/SKILL.md) | Reads a diff against the agreed plan before the PR — scope, Done conditions, weakened tests — plus one fresh-context bug read; Important / Nit / Pre-existing with `file:line`, and a flag for changes a human must read |
| [gh-batch-runner](skills/gh-batch-runner/SKILL.md) | Ships several planned Issues as one release: an Epic, one commit per Issue on `epic/**`, one PR |
| [setup](skills/setup/SKILL.md) | Installs the harness through a short interview — languages are asked, never auto-detected |

## The cycle

The skills form a bounded improvement loop: diagnose → file an Issue → plan →
resolve ⇄ verify.

```mermaid
graph LR
    Diagnose["🔍 Diagnose<br/>software-evaluation<br/>vulnerability-scan<br/>dependency-audit<br/>data-validation"]
    Visualize["📊 Visualize<br/>progress-dashboard"]
    Register["📋 Register Issues<br/>report-to-issues"]
    Draft["✍️ Draft Issue<br/>gh-issue-drafter"]
    Plan["🧠 Plan<br/>gh-issue-planner"]
    Resolve["🛠️ Resolve + Verify<br/>gh-issue-resolver"]
    Batch["📦 Batch Run<br/>gh-batch-runner"]
    Review["👀 Review before PR<br/>gh-pr-reviewer"]
    Rules["📐 Codify<br/>rule-proposer"]
    Triage["🔎 Triage DAST<br/>sakuda-triage"]

    Spec["📝 Requirements<br/>spec-interview"]

    Spec -- "docs/SPEC.md (project intent)" --> Draft
    Idea["💡 Rough idea<br/>(hand-written)"] -- "Loose 'what I want'" --> Draft
    Diagnose -- "Reports + JSON" --> Visualize
    Diagnose -- "Reports" --> Register
    Diagnose -- "Confirmed findings" --> Rules
    Rules -- "Approved rules (.semgrep/rules/)" --> Diagnose
    Sakuda["🌐 sakuda (DAST)"] -- "Findings via MCP" --> Triage
    Triage -- "Triage report" --> Register
    Triage -- "Confirmed findings" --> Rules
    Register -- "GitHub Issues" --> Plan
    Draft -- "Scoped GitHub Issue" --> Plan
    Plan -- "Agreed plan comment" --> Resolve
    Plan -- "Several Issues, one release" --> Batch
    Batch -- "One commit per Issue" --> Resolve
    Batch -- "One PR from epic/**" --> Done
    Resolve -- "Diff + agreed plan" --> Review
    Review -- "Important findings only" --> Resolve
    Resolve -- "Re-run diagnosis on the diff" --> Diagnose
    Diagnose -- "Regressions only" --> Resolve
    Resolve -- "PR + Code Changes" --> Done["✅ Verified PR"]
    Visualize -. "Track trends" .-> Done
```

### Who decides what

"A person reviewed it, so it is safe" stops being true once agents write most of
the code — nobody reads every line, and pretending otherwise is the risk. So
the cycle is built on a different question: **what can be delegated, what must
be enforced by a machine, and where does a person still have to decide?**

| Step | Who | Bounded by |
| --- | --- | --- |
| What to build, and how far | **A person** — approves the Issue and the agreed plan | — |
| Implementation and tests | The agent | The agreed plan; it never widens the scope |
| Verification | The agent — re-runs the diagnoses on its own diff | Fixes only what *it* broke, up to 3 iterations; what was already broken becomes an Issue |
| First review, before the PR | The agent, in a fresh context (`gh-pr-reviewer`) | Reads the diff against the agreed plan; read-only |
| Secrets, known vulnerability patterns, tests | **CI** — gitleaks, Semgrep, the test suite | Gates, not judgement; never loosened to pass |
| Changes a human must read | **A person** — flagged at the top of the PR | Auth, money, secrets, personal data, migrations, the checks themselves, dependencies — judged by what the change does, not by its path |
| Merge | **A person** | You land it, you own it |

Four rules keep that line where it is:

- **Diagnosis and review are read-only.** Reports, findings and Issues are the
  only output.
- **Implementation needs an agreed plan** — the comment `gh-issue-planner` posts
  on the Issue. Only a comment by someone with write access to the repository
  counts, so a plan posted by a GitHub App is not picked up. The resolver
  never widens scope beyond it.
- **Autonomy is bounded by attribution.** `gh-issue-resolver` fixes only what
  its own change broke. Findings that predate the change go to
  `report-to-issues`, never into the same PR.
- **A review is not evidence.** What an agent's review finds is a reason to fix
  or to look closer — never proof that a change is safe. Anything that must
  hold is enforced in CI.

Issues resolved one at a time are reviewed one at a time. A batch is reviewed
once as a whole — the epic branch against every member's plan — before its PR.

Step-by-step details, the batch flow and what each skill emits:
[docs/cycle.md](docs/cycle.md).

## maruda and maruda-office

maruda is a harness: skills, rules, hooks, CI and security gates. It is complete on its
own and runs nothing by itself — a person, or a tool the person chose, starts each step.
maruda-office (coming soon — still in development and not yet public) is a separate
product built on maruda that runs the cycle unattended. maruda-office needs maruda;
maruda does not need maruda-office.

| | maruda | maruda-office (coming soon) |
| --- | --- | --- |
| What it is | Methods and gates: skills, rules, hooks, CI, security checks, `setup` | An orchestrator: Issue queue, coordination between agents, parallel runs, run state, decision requests, risk-based merging, UI |
| Who starts a step | A person, in a session | The orchestrator |
| Batches | `gh-batch-runner` on `epic/**`, by hand | Its own Epics on `office/epic/**` |

**Using maruda alone.** Everything in this README is all you need; nothing checks for
maruda-office. maruda alone does not run unattended, but once you have approved a plan the
rest needs little from you:

| Step | With maruda alone |
| --- | --- |
| File the Issue, agree on the plan | **You** approve each |
| Implement → test → review → open the PR → verify | The agent, in your session. It stops when the plan turns out wrong or its fixes do not converge |
| Merge | **You** |

To get through several Issues, approve their plans first, then set a `/goal` (see the Tips
in [Quick start](#quick-start)). Claude Code's own permission mode decides how often it asks
before running a command; it does not replace the approvals above. `--unattended` is for a
caller you write yourself: it reads and writes files only, and the caller fetches the Issue,
commits and opens the PR.

**Using maruda-office (once it is released).** It does not run without maruda: it loads maruda as a plugin
pinned at a release tag (or a commit) and calls
`gh-issue-planner`, `gh-plan-reviewer`, `gh-issue-resolver` and `gh-pr-reviewer` with `--unattended`
(files in, a fixed header out — see [docs/cycle.md](docs/cycle.md)). The adapter that
does this belongs to maruda-office, not to maruda. maruda-office's branches all start
with `office/`, and the PR Agent template does not review those branches automatically
([docs/install.md](docs/install.md)). That exclusion goes by the branch name alone: a
branch a person names `office/…` is skipped too, while the `ai:pr-review` label and
`/review` still work. The decision is recorded in
[ADR 0011](docs/adr/0011-maruda-and-maruda-office.md).

## Install

### By use case

| Use case | Do this |
| --- | --- |
| **Claude Code, skills only** | The two `/plugin` commands in [Quick start](#quick-start) |
| **Another agent, or no plugin** | The `npx skills add` command in [Quick start](#quick-start) |
| **New project, languages decided** | Full one-liner below with your `--langs`, plus `--with-skills`. After the first push, add `--protect` |
| **New project, languages not decided** | Minimal one-liner below (rails only), then `/maruda:setup` later |
| **Existing project** | Full one-liner — existing `CLAUDE.md` / settings / hooks are never overwritten, settings hooks are merged. Then `/maruda:setup` |
| **Team repo** | Install with `--copy` (the default here) and commit `.claude/`, `CLAUDE.md`, `.github/`; teammates get everything on clone |
| **Prefer questions over flags** | Install the skills, then run `/maruda:setup` |
| **Make the gates block merges** | Re-run with `--protect` (needs `gh` auth with repo admin on a pushed default branch) |
| **Add AI PR review** | Add `--pr-agent` (or `--no-ci --pr-agent` if you already have CI) and set the `OPENAI_KEY` secret. Advisory only |
| **Update** | See [Update](#update) |

```bash
# Full (languages are explicit, never detected)
curl -fsSL https://raw.githubusercontent.com/northraystudio/maruda/main/harness/scripts/install.sh \
  | bash -s -- --langs go,typescript --pm pnpm --with-skills

# Minimal (rails only)
curl -fsSL https://raw.githubusercontent.com/northraystudio/maruda/main/harness/scripts/install.sh \
  | bash -s -- --minimal
```

### Full harness

Skills alone give you workflows. The harness adds the mechanical part: a lean
`CLAUDE.md`, four hooks (format-on-write, dangerous-command guard, session
context, stop nudge), score-aligned coding rules, and with `--langs` a strict
GitHub Actions CI plus a security scan (gitleaks and Semgrep gate from day one,
Trivy staged). Tool versions are pinned; the format hook never downloads code.

Existing files are never overwritten — a differing file is proposed as
`<file>.new` for you to merge. Supported languages: Go, Python, TypeScript,
JavaScript.

Everything the installer generates, every flag, the gate maturity ladder and
the other entry points (`setup.sh` from a clone, `--plugin`):
[docs/install.md](docs/install.md).

### Skills only

| Route | Command |
| --- | --- |
| Claude Code plugin (recommended) | `/plugin marketplace add northraystudio/maruda` → `/plugin install maruda@northraystudio`. Skills arrive as `/maruda:<skill>` |
| Any agent via CLI | `npx skills add northraystudio/maruda --skill '*' --agent claude-code -y --copy` (`--skill spec-doc` for one) |
| Manual copy | `cp -r skills/* .claude/skills/` |
| Git submodule | `git submodule add https://github.com/northraystudio/maruda.git .claude/maruda` |

Pinning the plugin to a release, and the `npx` picker's "nothing pre-selected"
gotcha: [docs/install.md#skills-only](docs/install.md#skills-only).

### Update

```bash
claude plugin marketplace update northraystudio   # refresh the marketplace first
claude plugin update maruda@northraystudio        # then the plugin
```

Run `/reload-plugins` in an open session afterwards. Harness files written into
your project are not part of the plugin — re-run the install command, and
review any `<file>.new` it proposes. Pinned tags, "already at the latest
version" and the rest: [docs/install.md#update](docs/install.md#update).

## Usage

Describe the task and the matching skill is applied, or call one directly:

```
/maruda:software-evaluation src/backend/
/maruda:vulnerability-scan src/
/maruda:dependency-audit .
/maruda:dependency-audit . and generate an SBOM (CycloneDX)
/maruda:data-validation db/
/maruda:spec-interview
/maruda:spec-doc src/
/maruda:progress-dashboard
/maruda:report-to-issues docs/evaluation/myapp.20260406.md
/maruda:sakuda-triage
/maruda:rule-proposer docs/security-audit/myapp.20260406.md
/maruda:gh-issue-drafter
/maruda:gh-issue-planner #42
/maruda:gh-plan-reviewer #42
/maruda:gh-issue-resolver #42
/maruda:gh-pr-reviewer #42
/maruda:gh-batch-runner
/maruda:setup
```

Natural-language triggers work in English and Japanese — "Scan src/ for
vulnerabilities", "Issue #42を実装して", "セットアップして". Skills installed
with `npx skills add` have no namespace: `/spec-doc`, `/setup`, and so on.

## Examples

![Progress Dashboard](examples/progress-dashboard/dashboard.png)

`examples/progress-dashboard/` holds sample evaluation, security-scan and
dependency-audit JSON plus the self-contained `dashboard.html` they produce —
open it in a browser.

## More

- **Decisions** are recorded as ADRs in [`docs/adr/`](docs/adr/): why skill
  names dropped their prefix, why hooks stay in the installer, why the
  repository root is the plugin and its marketplace, how releases are cut, how
  maruda and maruda-office split the work.
- **Skills** are Markdown files that give an agent the knowledge, workflow and
  output template for one task. Once installed, Claude Code applies the
  matching skill when a request fits — no manual prompting.
- **The name** is *marutto* (まるっと, "the whole lot") plus **DA** — Dev with AI:
  skills, rules, CI and security gates arrive together.
- **Renamed from `dev-skills`** (`ymd38/dev-skills` → `northraystudio/maruda`,
  2026-09-20). Old URLs redirect; projects installed under the `yds-` names
  should follow the [migration note](docs/install.md#migrating-from-the-yds--names).

## License

[MIT](LICENSE)
