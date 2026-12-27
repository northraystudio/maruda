# 0012. Reviewing a plan is its own skill, and its findings can end at a person

- Status: Accepted
- Date: 2026-12-28
- Issue: #157 (with #156)
- Relates to: [0007](0007-pre-pr-review-is-a-thin-plan-conformance-skill.md),
  [0011](0011-maruda-and-maruda-office.md)

## Context

In the interactive cycle a person reads the plan before agreeing to it. A caller that runs
the cycle itself has no such moment, and maruda-office had written its own short prompt to
have a second agent read the plan. 0011 says it does not reimplement maruda's methods, so
it asked maruda for one.

`gh-pr-reviewer` is not that review. It measures a diff against the agreed plan and takes
the plan as right (0007); before implementation there is no diff, and the plan is the thing
in question.

## Decision

- **A separate, read-only skill, `gh-plan-reviewer`.** Teaching `gh-pr-reviewer` to doubt
  the plan would blur the one check it owns.
- **It works without an orchestrator**, on an agreed-plan comment or a plan handed over.
  `gh-issue-planner` does not call it: there, a person agrees to the plan.
- **Two classes, Important and Nit**, as in `gh-pr-reviewer`, and the verdict follows from
  them: `revise` with an Important finding, `proceed` without. A caller needs no severity
  threshold of its own.
- **"Fix it" and "ask a person" are different verdicts.** An objection to the approach is
  first an ordinary finding. When the planner declines it with a reason and the reviewer
  still cannot agree, the verdict is `decision-required`. The person's answer then counts as a
  requirement and the question is not asked again. How many rounds are allowed stays
  the caller's limit.
- **The risk is an opinion, on a scale the caller owns.** `risk-scale.md` gives the meaning
  of the levels; without it there is no `RISK` line. maruda keeps no scale: a level only
  matters to whoever merges by it, and maruda alone does not. The planner and the reviewer
  judge separately, so neither writes its level anywhere but on that line.
- **`CONTRACT` stays 1.** The headers of the other three skills do not change, and a line
  that depends on an optional input is never seen by a caller that does not pass it.
- **One reader, one pass**, for the reasons in 0007.

## Consequences

- The shared contract block now has four copies; the tests compare them.
- The rules for the `RISK` line are written in two skills, not in the shared block, because
  the resolver and `gh-pr-reviewer` have no such line.
- A caller that feeds a review back to the planner must leave out the header, or the
  planner sees the reviewer's `RISK`. The skill cannot enforce that.
- The review is model output: a reason to revise or to ask, never evidence that a plan is
  safe.
