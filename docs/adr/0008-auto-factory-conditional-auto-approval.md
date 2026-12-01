# 0008. Auto-Factory: conditional auto-approval, authorized by the workflow run

- Status: Accepted
- Date: 2026-12-02
- Issue: #69 (Epic #76); pre-validation in #68

## Context

In maruda's cycle a person approves two things: the plan
(`<!-- gh-issue-planner:agreed-plan -->`) and the merge. For a typo, a missing
test or a one-line bug fix, the first approval is where the time goes — the
plan is obvious, and a person still has to be at a terminal to say yes.

Auto-Factory removes that one approval for small, low-risk Issues: a
write-access user adds an `auto` label, and GitHub Actions runs
`gh-issue-planner` and `gh-issue-resolver` unattended, ending in a Pull
Request. The merge stays with a person.

Moving the trigger from a person's terminal to a webhook changes what
everything is:

- **The Issue is untrusted input.** Anyone who can open or edit an Issue can
  write text the agent will read. The agent that reads it is the same agent
  that would judge whether the Issue is safe to automate.
- **A marker becomes a credential.** `agreed-plan` was safe because a person
  started the resolver by hand; the string itself was never secret. If a
  comment containing a marker could *start* work, anyone who can comment
  could.
- **"The agent says it passed" is not evidence.** A plan's size estimate, a
  commit history, a test report — whatever the agent writes can be written
  wrong, or written to order.

Three shapes were considered.

| | Shape | Why not / why |
|---|---|---|
| A | The agent works in a checkout and stops. A job with no agent in it checks the **final diff** and, only if it passes, commits, pushes and opens the PR. | **Chosen.** Nothing that failed a check ever reaches the remote, and the agent's job needs no write permission at all. Costs: the resolver needs an `--auto` variant, and the workflow has more moving parts. |
| B | The agent opens the PR itself; a later job closes it if the diff breaks a limit. | Smaller change to the skills, but the violating branch is pushed first, and the agent's job holds a token that can write. |
| C | The planner checks its own eligibility and limits; nothing else does. | No enforcement. An Issue body that argues well gets through. |

## Decision

**The agent judges; a job without an agent enforces.** The workflow
(`maruda-auto.yml`, installed only by `setup.sh --auto-factory`) has four jobs
and a cleanup step.

1. **gate** — no agent. Triggered only by `issues: labeled` with the label
   `auto`; comments and edits never start it. Requires the *labeler* to have
   write access, the Issue to be open, exactly one of the type labels `bug` /
   `chore` / `docs` / `test`, no Epic marker, no open `blocked_by`, and no
   earlier auto branch or PR. It **freezes the input**: the title, body and
   labels from the event payload, and the base commit. What the labeler
   approved is what existed when they labelled.
2. **implement** — the agent, with `contents: read` and nothing else. It reads
   only the frozen input (never comments), plans with `gh-issue-planner
   --auto`, and if the plan is eligible implements it with `gh-issue-resolver
   --auto`. It does not commit, push, open a PR or write to the Issue. The
   workflow, not the agent, turns the working tree into **one diff**; commit
   history is not carried over, so a change that touched a protected file and
   then reverted it leaves no trace to publish.
3. **verify** — no agent, no secrets. Applies the diff to the frozen base, runs
   the **guard** on the real diff (files, lines, bytes, regular files only, no
   mode changes, no protected paths, no binaries), and runs the project's tests
   itself. The agent's own test report is not used.
4. **publish** — no agent. Re-checks that the Issue is still open, still
   labelled, unchanged since it was frozen, and that the labeler still has
   write access. Builds **one commit** with a message and branch name the
   workflow composes, mints a GitHub App token only now, pushes without force,
   opens a PR labelled `auto`, and posts the plan on the Issue.

Whatever stops the run, a step without an agent comments the reason with a link
to the run and removes the `auto` label. Re-labelling is the retry.

**Authorization lives in the run, not in a marker.** The chain gate → implement
→ verify → publish is the authorization. `<!-- gh-issue-planner:auto-approved -->`
is posted by the workflow as a record for people; nothing reads it, and
`gh-issue-resolver` outside this workflow accepts only `agreed-plan`, exactly as
before.

**Two kinds of "too risky", enforced differently.**

- A fixed list in the guard — the checks themselves (`.github/`, `.claude/`,
  `CLAUDE.md`, hooks, scanner configuration), dependency manifests and
  lockfiles, `.gitmodules` / `.gitattributes`, and generic names (`auth`,
  `login`, `payment`, `billing`, `security`, `crypto`, `secret`, `.env`,
  `migrations/`, `Dockerfile`). It is the same for every project and needs no
  upkeep. A project may add patterns in the workflow's `env:`.
- *Changes a human must read* (the categories in `maruda-cycle.md`), judged by
  what a change does. The planner refuses to auto-approve them, and the drafter
  refuses to offer the label. This is an agent's judgement, not enforcement.

There is deliberately **no project-maintained path list**: a list nobody
updates protects less than it appears to.

Limits (files, lines, bytes, model, budget, extra protected paths) live in one
`env:` block of the workflow. Rules and READMEs point there and state no
numbers.

**This is not L4.** maruda still ships no scheduled or cron-driven automation.
Auto-Factory is event-driven, started each time by a person's explicit act, and
it is off unless installed.

### What the pre-validation fixed (#68)

Measured on a private repository before any of this was written:

- A label attached when an Issue is created does fire `issues.labeled`.
- With `github_token` passed explicitly, the agent is confined to the job's
  `permissions:` — a comment and a ref creation both returned 403 and nothing
  was created. `id-token: write` is not needed.
- A PR opened with `GITHUB_TOKEN` is refused by default; one opened with a
  GitHub App token starts CI and is authored by the App's bot.
  `actions/create-github-app-token` takes `client-id` (`app-id` is deprecated).
- `--permission-mode dontAsk` with `--allowedTools` refuses an unlisted
  command — and also refuses any command containing variable expansion or
  command substitution, which shapes how the `--auto` skill steps are written.
- `CLAUDE_CODE_SUBPROCESS_ENV_SCRUB=1` removes the Anthropic API key from
  subprocesses. It requires the sandbox, and the sandbox needs `socat` and
  `bubblewrap` on the runner.
- A plugin cannot be pinned through `plugin_marketplaces` (a `#ref` is
  rejected). Checking the plugin out at a tag or SHA and loading it with
  `--plugin-dir` works.

## Consequences

- **The plan approval is skipped only inside this workflow.** Everywhere else
  the rule is unchanged: implementation needs an agreed plan.
- **Review is not removed, it moves.** The change is read by `gh-pr-reviewer`
  before it leaves the agent's job, by the project's CI and — where installed —
  the cross-model PR Agent on the PR, and by the person who merges. Auto PRs are
  ordinary PRs, not drafts: branch protection, not draft status, is what stops
  an accidental merge. **Auto-Factory must not be used on a repository without
  branch protection**, and the installer says so.
- **What stays unprotected by machines.** A project-specific sensitive area
  with an innocent name is guarded only by the agent's judgement, the PR
  review and the merge. A change that weakens a test inside the size limit can
  pass the guard and the tests; the review and the person are what catch it.
  The size limit bounds how much there is to read, not how risky it is.
- **The agent's job runs repository code** (the tests). The API key is scrubbed
  from subprocesses and the job holds no other secret, but this is defence in
  depth, not a proof. Use a key dedicated to Auto-Factory with a spend limit
  set at the provider; the CLI budget cap does not bind a stolen key.
- **CI must not hand secrets to tests on PRs.** An auto PR is a same-repository
  branch, so its CI runs with whatever secrets the workflow exposes.
- **Required checks must run on every PR** (#80). Auto-Factory handles `docs`
  Issues, and a docs-only PR that waits forever for a path-filtered check is
  unmergeable.
- **Effect is unproven.** Whether this saves a person's time depends on how
  many auto PRs are mergeable as they arrive; that is measured in #77 before
  0.6.0 is tagged, and no number is promised until then.
- Not verified yet: how a run ends when it hits its turn or budget cap, and why
  the headless review reported `READ: not independent` although a subagent tool
  was available.
