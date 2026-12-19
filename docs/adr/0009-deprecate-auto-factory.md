# 0009. Deprecate Auto-Factory; unattended runs move to maruda-office

- Status: Accepted
- Date: 2026-12-19
- Issue: #106 (deprecation); removal in #107; inventory in #100
- Relates to: [0008](0008-auto-factory-conditional-auto-approval.md), which stays as the record of how Auto-Factory was built

## Context

Auto-Factory (0008) lets a write-access user's `auto` label send a small Issue through
plan, implement and a Pull Request without a person at the terminal. It is the only part
of maruda that runs the cycle on its own: it carries a queue (the label), a run state
(the workflow), and a decision about when a change may proceed without a person.

Those are the concerns of a separate product, maruda-office (coming soon): an Issue queue, coordination
between agents, parallel runs, state, decision requests to a person, risk-based merging,
Epics and a UI. Keeping a second, smaller orchestrator inside maruda would mean two places
that decide when an agent may act alone, with two sets of safety controls to keep equal.

maruda itself is meant to stay a harness: methods (skills), quality gates and security
checks that work with or without any orchestrator. Neither product requires the other.

Auto-Factory was opt-in and recent. An inventory (#100) found no installation outside
maruda's own private verification repository; installations that are not visible to a
search (private repositories elsewhere) cannot be ruled out.

## Decision

- Auto-Factory is **deprecated** now and **removed in a later release** (#107). The
  removal does not wait for maruda-office to be finished.
- Until the removal, `setup.sh --auto-factory` still writes the workflow and the guard,
  and says that it is deprecated. The `setup` interview no longer offers it; it is used
  only when a user asks for it by name, after being told it is deprecated.
- maruda keeps no resident orchestrator. Unattended runs belong to maruda-office.
- What survives the removal:
  - The unattended modes of `gh-issue-planner` and `gh-issue-resolver` are generalised
    into a caller-neutral non-interactive mode (#101) instead of being deleted, and
    `gh-pr-reviewer` gains one. maruda states the contract (files in, fixed headers out,
    no writes, no `gh`); **enforcing** it — credentials, network, write access — is the
    caller's responsibility, and maruda does not provide that enforcement.
  - The guard (`maruda-auto-guard.sh`) and its tests are not kept in maruda. maruda-office
    takes them from the last release tag that still contains them.
  - The safety controls of 0008 are carried over as requirements of maruda-office; the
    migration checklist is recorded on #100.
- The rule that a comment carrying `<!-- gh-issue-planner:auto-approved -->` is not an
  agreed plan stays: those comments remain on existing Issues.

## Consequences

- Between the removal and maruda-office being usable, maruda has no unattended path. The
  owner accepted this gap.
- Each step is a separate release: this deprecation is a minor version; the removal,
  which drops a `setup.sh` flag and renames the `--auto` mode, is the next minor version.
- A project that installed Auto-Factory keeps its copied workflow until it removes it.
  The copied workflow loads the maruda plugin at a pinned tag, so it keeps running the
  version it was installed with; it does not break when maruda removes the feature.
- 0008 remains the record of the design and of what was measured; it is not rewritten.

## Removal (#107, 0.9.0)

- Removed in 0.9.0: the workflow and guard templates, `setup.sh --auto-factory` (it now
  fails with an error naming this ADR), their tests, the `--auto` mode of
  `gh-issue-planner` and `gh-issue-resolver`, and the `auto` label offer in
  `gh-issue-drafter` and `report-to-issues`. `--unattended` (0.8.0) is the
  non-interactive mode that remains.
- The last release that contains the guard and its tests is `maruda--v0.8.1`; maruda-office
  takes them from there.
- A project that installed Auto-Factory removes `.github/workflows/maruda-auto.yml` and
  `.github/scripts/maruda-auto-guard.sh` by hand when it no longer wants them.
