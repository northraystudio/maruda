# 0011. maruda and maruda-office: separate responsibilities

- Status: Accepted
- Date: 2026-12-21
- Issue: #105 (inventory and plan: #100–#107)
- Relates to: [0009](0009-deprecate-auto-factory.md), which removed Auto-Factory and first
  said that unattended runs belong to maruda-office

## Context

0009 removed the only part of maruda that ran the cycle on its own, and said in passing
that maruda keeps no resident orchestrator and that neither product requires the other.
It recorded those as part of a deprecation, not as the split itself, and said nothing about
where the code that connects the two lives. The second statement was also wrong: the owner
decided that maruda-office is built on maruda, like an extension of it, and does not run
without it (agreed with maruda-office on 2026-12-21).

maruda-office (coming soon) is a separate product: an Issue queue, coordination between
agents, parallel runs, run state, decision requests to a person, risk-based merging,
Epics and a UI. It runs maruda's skills; maruda does not run it. Since 0009 the two have
been fitted together piece by piece — a non-interactive mode for three skills (#101), a
branch exclusion in the PR Agent template (#103), the boundary for `gh-batch-runner`
(#104). This ADR records the split those pieces follow.

## Decision

- **maruda is a harness, complete on its own.** Skills, rules, hooks, quality gates,
  security checks and `setup`. A project that uses only maruda needs nothing else.
- **maruda keeps no resident orchestrator.** Queueing, coordination between agents,
  parallel runs, run state, decision requests, risk-based merging and the UI are
  maruda-office's.
- **The dependency runs one way.** maruda does not need maruda-office and never checks
  for it. maruda-office is built on maruda and does not run without it: it loads maruda
  as a plugin pinned at a release tag (or a commit), and does not reimplement maruda's
  skills. This replaces 0009's "neither product requires the other".
- **What a pin promises.** A release tag is what maruda supports. A caller may pin a
  commit instead — to try a fix before it is released, for instance — but maruda
  promises nothing for a commit without a tag. Whether the `--unattended` contract
  still fits is read from `CONTRACT:`, not from the version or the pin.
- **The adapter lives in maruda-office.** The code that prepares inputs, calls maruda's
  skills, reads their results and acts on them is maruda-office's. maruda ships no
  integration code for it.
- **What maruda offers to a caller** — maruda-office or any script — is a small, stated
  surface:
  - the `--unattended` mode of `gh-issue-planner`, `gh-issue-resolver` and
    `gh-pr-reviewer`: files in, a fixed header out, `CONTRACT: 1`; *(`gh-plan-reviewer`
    joined them in 0.11.0, #157 — see 0012)*
  - the cross-skill markers (CLAUDE.md), which are never renamed;
  - the `## 受入条件` heading of a drafter Epic, which is never renamed;
  - in the PR Agent template, no automatic review for branches starting with `office/`.
- **Enforcing the contract is the caller's.** The `--unattended` rules say how a skill
  behaves; credentials, network and write access are withheld by the caller. maruda
  provides no sandbox.
- **`gh-batch-runner` stays a method for manual use** (#104). It gets no `--unattended`
  mode and is not called by an orchestrator; an orchestrator runs an Epic's children
  through the `--unattended` skills and does the whole-branch work itself. The branch
  namespaces stay apart: `epic/` for `gh-batch-runner`, `office/epic/` for maruda-office.
- **`office/` is a prefix reserved for maruda-office's branches**, which all start with
  it. The PR Agent exclusion is decided by the branch name alone: a branch a person names
  `office/…` is not reviewed automatically either. The `ai:pr-review` label and `/review`
  still run on any branch.

## Consequences

- A change to the `--unattended` header words, sections or file names raises `CONTRACT`;
  the plugin version alone does not tell a caller the contract changed. *(Clarified in
  0.10.19, #156: a header line that appears only when the caller passes an optional input
  does not raise it.)*
- maruda-office pins maruda at a tag and moves the pin on its own schedule; a maruda
  release never has to wait for it.
- maruda does not test the combination. Its tests check parts of its own side of the
  surface — the `--unattended` contract blocks and headers, the drafter's markers and
  Epic heading, the `office/` exclusion; maruda-office tests its adapter against a
  pinned maruda.
- Between Auto-Factory's removal and maruda-office being usable, maruda has no
  unattended path of its own (0009).
- 0009 is not rewritten; this ADR is where the split is recorded.
