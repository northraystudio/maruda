# 0013. A finding's class weighs likelihood and harm, not possibility

- Status: Accepted
- Date: 2026-12-31
- Issue: #160
- Relates to: [0007](0007-pre-pr-review-is-a-thin-plan-conformance-skill.md),
  [0012](0012-plan-review-as-a-separate-skill.md)

## Context

Both reviewers called a finding Important when it was true and broke something. Neither
asked how likely it was. In maruda-office one plan went back six times, the later rounds for
one finding each; among them was a case that needs two overlapping settings and does no
harm when it happens.

## Decision

- **Likelihood and harm decide.** An Important finding that depends on a condition names it
  and shows that the intended use of the code meets it. A rare case with little harm is a Nit.
- **Some things are never weighed.** What can be checked as a fact — a missed Done
  condition, something built that was not asked for, a weakened check, a safeguard taken out,
  a file missing from the impact scope — stays Important. So does anything that reaches authentication or
  authorization, secrets, personal data, money or loss of data, however rare.
- **The intended use, not this repository's settings.** A tool that runs on other
  repositories would otherwise pass defects its users meet every day.
- **True but outside the Issue** is a Nit that starts with `issue candidate:`. It gets no
  class of its own: the headers and `CONTRACT` stay as they are.
- **`gh-plan-reviewer` reports every Important finding at once.** In a later review, a new
  finding about an unchanged part is lowered, but only when the caller hands over the
  previous plan (`prev-plan.md`), and never for the things above.
- **No exception to the resolver's impact scope.** A small fix outside it would be reported
  as out of scope by `gh-pr-reviewer`, and the agent that wrote the change would be the one
  to widen its own wall. A caller that runs out of rounds revises the plan instead.

## Consequences

- Fewer rounds, but not by much from the classes alone: most findings of the case above
  concerned authorization and stay Important. Reporting all at once matters more, and an
  instruction cannot guarantee it.
- A misjudged likelihood hides a real defect in a Nit. A caller should show the Nits to the
  person who reads the Pull Request.
- The tests check the wording only. How the rules behave was tried by hand on plans and
  diffs with planted faults; the results are in the Pull Request of #160.
