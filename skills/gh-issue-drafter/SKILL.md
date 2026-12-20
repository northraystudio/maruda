---
name: gh-issue-drafter
description: "Turn a rough, hand-written intent into a well-scoped GitHub Issue before planning starts. Takes a loose 'what I want' from the user, proposes the missing structure (Done definition, Out of scope, Design constraints), gets the user's approval, and creates the Issue via the gh CLI with a scoped-issue marker so gh-issue-planner can pick it up. When the intent is too large for one Issue, it proposes splitting it into independent Issues or an Epic with sub-issues. This is the human-authored counterpart to report-to-issues (which registers machine-generated findings). Use when the user wants to file a new Issue from a rough idea, is about to write an Issue by hand, or asks to turn a note/thought into an Issue. Given a requirements document (default docs/SPEC.md), it splits the current stage's scope into feature chunks and files an Epic or an Issue per chunk, skipping what already exists. Triggers include requests like Issueを起こして / Issueを作って / ざっくり書くのでIssueにして / SPEC.mdからIssueを作って / 要件からEpicを切って, 'draft an issue', 'create an issue for', 'turn this into an issue', 'file an issue', 'file the epics from the spec'. Does NOT plan or implement — hand off to gh-issue-planner for the response plan, then gh-issue-resolver for implementation."
---

# GitHub Issue Drafter

## Overview

The quality of everything downstream — the plan, the reviews, the implementation, the
CI verification — is capped by the quality of the Issue that starts it. A rough,
one-line Issue forces every later step to guess at the author's intent.

This skill takes the user's rough intent (the *What*) and, without slowing them down,
proposes the three things a hand-written Issue almost always omits: a machine-checkable
**Done definition**, an explicit **Out of scope**, and optional **Design constraints**.
The user approves or edits the proposal, then the skill creates a structured GitHub
Issue tagged with a marker that `gh-issue-planner` recognizes.

**Scope boundary:** this skill only drafts and files the Issue. It does not investigate
code, propose a response plan, or implement anything. Hand off to `gh-issue-planner`
once the Issue exists.

## When NOT to expand

If the user's input already contains a clear Done definition and scope (e.g. they pasted
a fully-formed Issue, or a `report-to-issues` output), do not re-interrogate them — just
confirm and file. The goal is to fill gaps, not to add ceremony to Issues that are
already well-formed. The size check (Step 2.5) follows the same rule: no signal, no
question.

## Workflow

### Step 1: Capture the rough intent

Take the user's input as the raw *What*. Do **not** ask them to rewrite it or expand it
themselves — capturing intent cheaply is the whole point. If the input is a single line,
that is fine.

If the input is a requirements document — a file the user names, or "from the spec" with
no file — follow *From a requirements document* below instead of Steps 2.5–4. Step 2 still
gives each Issue it files its type label.

If repository context is unclear, establish it:

```bash
gh repo view --json nameWithOwner
```

### Step 2: Classify

Infer the Issue type to guide the Done definition and label. Keep it lightweight — one
signal is enough.

| Signal in the intent | Type | Label | Done tends to look like |
|---|---|---|---|
| broken, error, crash, regression | Bug fix | `bug` | a failing case now passes / reproduces no longer |
| add, support, new, want | Feature | `feature` | new behavior is exercised by a test |
| clean up, restructure, extract, rename | Refactor | `refactor` | behavior unchanged, tests still green |
| doc, readme, explain | Docs | `docs` | the doc reflects current code |

### Step 2.5: Size check

Judge the size from the intent and your draft only — do not read code (*Stay in your
lane*). Consider splitting when any of these signals is present:

- the Done conditions do not fit in three
- the Done conditions are independent of each other
- the types are mixed (e.g. feature + refactor)
- Out of scope cannot be written, or is too broad to mean anything
- the What lists several independent goals

**No signal → go straight to Step 3 and ask nothing.** With a signal, name the signals
you saw and offer three choices as a draft, recommended one first, so the user only
approves:

| Choice | When | Result |
|---|---|---|
| **a. Keep one Issue** | Not big enough to be worth splitting | Continue with Step 3 as usual |
| **b. Split into independent Issues** | The parts may ship separately | Several scoped Issues, no Epic |
| **c. Epic + sub-issues** | The parts should ship together | An Epic holding scoped sub-issues — the entry point to `gh-batch-runner` |

Size alone never makes an Epic. `gh-batch-runner` treats an Epic as Issues that **ship
together**, so choose c only for that; a large request whose parts ship separately is b.

For b and c, draft every child Issue in the Step 3 format (やること / 完了条件 /
触らない範囲 / 設計方針) and present them all at once — one approval files them all.

### Step 3: Propose the missing structure

This is the core of the skill. From the rough intent, **draft** the following and present
it for the user to approve or edit. The user's job shrinks from *writing* to *approving*.

- **Done (完了条件)** — 1–3 conditions, each phrased so a machine or a fresh reviewer can
  judge it. Prefer conditions that map onto an existing test, lint, type check, or spec
  assertion. Write each one as **observable behavior**, never as a means ("add X",
  "introduce a Y class") — a means in the Done pre-decides the implementation and stops
  the planner from finding that something cheaper is enough. This becomes the contract that `gh-issue-planner` plans against and that the
  post-implementation review checks for *consistency* (did the implementation match the
  declared Done?).
- **Out of scope (触らない範囲)** — the single highest-leverage field. List what must not
  change, what boundaries must not be crossed, and any "works but kills reusability"
  traps (e.g. do not break an existing provider/abstraction layer). This is what lets the
  planner-stage review reject a wrong *direction* before any code is written.
- **Design constraints (設計方針)** — non-functional intent the author holds but
  rarely writes down: reusability/horizontal-deployment expectations, layering rules,
  performance or security posture. Always include the 作る前の確認 (check before building) line below as the
  default; add the author's own constraints after it when present — they sharpen the
  planner's direction review.

Present the draft in the user's language:

```
## <proposed title>

### やること (What)
<the user's rough intent, lightly tidied — not expanded>

### 完了条件 (Done)
- <machine-checkable condition 1>
- <condition 2, if any>

### 触らない範囲 (Out of scope)
- <what must not change / boundaries to preserve>

### 設計方針 (Design constraints)
- 作る前の確認: 要るか → 既にあるか → 標準ライブラリ → プラットフォーム → 既存の依存 → 1行 → 最小の実装、の順に確かめ、足りたところで止める
- <the author's non-functional intent, if any>

---
提案です。このまま起票して良いですか？ 修正があれば指定してください。
(Proposal — file as-is, or tell me what to change.)
```

### Step 4: Confirm

- **Never create the Issue without explicit user approval.**
- If a field is genuinely ambiguous, ask **one** focused question — do not interrogate.
- If the user says the Done condition can't be machine-checked, keep it but flag it: an
  Issue whose Done is only human-judgable should stay human-verified downstream (do not
  let it be auto-resolved). Note this in the Issue body.
- Apply edits and re-present only if the change was substantial.

### Step 5: Ensure the label exists

`gh issue create --label` fails if the label does not exist in the repository. Check
first and create if missing (same approach as `report-to-issues` Phase 5):

```bash
gh label list --json name | jq -r '.[].name'
gh label create "<label>" --color "<hex>"
```

| Label | Color |
|---|---|
| `bug` | `#d73a4a` |
| `feature` | `#a2eeef` |
| `refactor` | `#cfd3d7` |
| `docs` | `#0075ca` |
| `epic` | `#3e4b9e` |

### Step 6: Create the Issue

After approval, create the Issue. Embed the marker comment so `gh-issue-planner` can
recognize a pre-scoped Issue.

```bash
gh issue create \
  --title "<title>" \
  --label "<type-label>" \
  --body "$(cat <<'EOF'
## やること

<what>

## 完了条件

- <done 1>
- <done 2>

## 触らない範囲

- <out of scope>

## 設計方針

- 作る前の確認: 要るか → 既にあるか → 標準ライブラリ → プラットフォーム → 既存の依存 → 1行 → 最小の実装、の順に確かめ、足りたところで止める
- <the author's design constraints, if any>

---
<!-- gh-issue-drafter:scoped-issue -->
*Generated by `gh-issue-drafter` — Done/Out-of-scope/constraints were author-approved. Use `gh-issue-planner` to produce the response plan.*
EOF
)"
```

Check the exit code. On failure, report the error to the user instead of retrying blindly.

Report the created Issue number and URL back to the user, and offer the handoff:

> Issue #<n> を起票しました。続けて `gh-issue-planner` で対応方針を立てますか？

### Step 6.5: Several Issues (choices b and c)

**b — independent Issues.** Create each child exactly as in Step 6, then hand off:

> Issue #<n1>, #<n2> を起票しました。それぞれ `gh-issue-planner` で対応方針を立てますか？

**c — Epic + sub-issues.** Create each child as in Step 6 (scoped-issue marker and all),
then the Epic. The Epic uses the same label and title as `gh-batch-runner` Step 1, but a
marker of its own: it holds the overall goal, its `## 受入条件` and the member list — each
Issue's Done conditions live in the children.

```bash
gh issue create --title "Epic: <what ships together>" --label epic --body "$(cat <<'EOF'
## 目的

<the overall goal, in one or two sentences>

## 受入条件

- [ ] <what a person checks, once, to accept the whole Epic>
- [ ] <…>

## 子 Issue

- #<n1> <title>
- #<n2> <title>

依存順は gh-issue-planner で確定する。

---
<!-- gh-issue-drafter:epic -->
*Generated by `gh-issue-drafter`. Membership is the sub-issue list; plan the child Issues, not this one.*
EOF
)"
```

**`## 受入条件` is a contract, not decoration.** A downstream orchestrator reads this
section as the checklist for the Epic's acceptance review, so the heading is exactly
`## 受入条件` and every item is a `- [ ]` line — like the markers, never rename or reformat
it. The items describe what a person verifies once, across the children, to accept the
Epic as a whole; draft them with the children and get them approved in the same pass.

Attach each child exactly as `gh-batch-runner` does — the REST **integer id**, with `-F`:

```bash
sub_id=$(gh api repos/{owner}/{repo}/issues/<child-number> --jq .id)
gh api -X POST repos/{owner}/{repo}/issues/<epic-number>/sub_issues -F sub_issue_id="$sub_id"
```

Record `blocked_by` only for a dependency the user stated, or a tentative one the user
approved — otherwise leave it to `gh-issue-planner`. Then hand off:

> Epic #<e>（子 Issue: #<n1>, #<n2>）を起票しました。子 Issue をそれぞれ `gh-issue-planner` で計画してから、`gh-batch-runner` に Epic #<e> を渡してください。

## From a requirements document

The requirements document (`spec-interview` writes it) already holds what Steps 2–4 would
otherwise draft: the features, the stage's scope, its done criteria, what is not built.
This path turns **the current stage** of it into Issues — never every stage at once.

### R1: Find the document and make sure it states requirements

1. Take the file the user named; else the path the `## Project` section of `CLAUDE.md`
   gives; else `docs/SPEC.md`. If none exists, say so and offer `/maruda:spec-interview`.
2. **Stop if it is code-derived output of `spec-doc`** — a file that starts with a
   `# Specification:` title followed by a `> Last Updated: … | Scope: …` line. It describes
   what the code does, not what should be built; filing Issues from it would turn the
   current code into requirements.
3. Read the sections by meaning, not by heading. The stage comes from スコープ (PoC,
   prototype, MVP, release). If the document names no stage, ask that **one** question;
   if スコープ or 主な提供機能 is missing, stop and offer `/maruda:spec-interview`.

### R2: Cut the current stage into chunks

Take the features under 主な提供機能 that スコープ builds in this stage — nothing it
lists as not built — and group them into **feature chunks**. Each chunk is one of:

| Chunk | When | Filed as |
|---|---|---|
| **Epic + sub-issues** | Its parts ship together, and a person can check its acceptance criteria in one review | An Epic with `## 受入条件` (Step 6.5 c) and scoped children |
| **Independent Issue** | It can ship as a single Issue | One scoped Issue (Step 6) — an Epic of one child is too small |
| **Split further** | Its acceptance criteria could not be checked in one review, or it mixes features that ship apart | Two or more chunks |

Then map the document onto each chunk:

| Requirements document | Becomes |
|---|---|
| 完了条件 (done criteria) | the Epic's `## 受入条件`, and each child's 完了条件 |
| スコープ — what is not built, 制約 | each child's 触らない範囲 and 設計方針 |
| 未決定事項 (open decisions) | an Issue that makes the decision, or `blocked_by` on the chunk that depends on it |
| the order the features need | `blocked_by` between chunks |

`blocked_by` on an Epic records the order for people and for a downstream orchestrator;
no maruda skill enforces it — `gh-batch-runner` orders the children *inside* one Epic. When
a child of one chunk cannot start before another chunk lands, record `blocked_by` on that
child as well.

Every child is drafted in the Step 3 format, and its Done conditions follow Step 3's rules
(observable behaviour, never a means).

### R3: Do not file what already exists

A second run — after the document was revised, or the first run was cut short — must not
file the same chunk twice. List the repository's Issues, open **and closed** (a closed
Issue is a chunk already done, not one to file again):

```bash
gh issue list --state all --limit 1000 --json number,title,state,labels,body
```

The list is newest first and stops at the limit without saying so. If it returns exactly
as many Issues as the limit, the oldest are missing — raise the limit and list again until
it returns fewer; never compare against a list that may be cut short.

Compare each drafted chunk and child with them by meaning — the feature it covers, not
the wording of the title. A match is not filed; show it in the list with the Issue it
matches. An **open** Epic that lacks a child the document now calls for gets only the new
child, attached to that Epic — and, when the Epic's `## 受入条件` does not cover it, the
items to add, shown in the same list. A **closed** Epic has shipped: what the document now
adds to it is a new chunk (a new Epic or an Issue), never a child of the closed one.

### R4: Show everything once, then file

Present the whole result in one message — every Epic with its `## 受入条件` and children,
every independent Issue, every `blocked_by`, and every match from R3 marked
`既存 #<n> — 起票しない` — and ask once. **Nothing is filed before that approval: no
Issue, no sub-issue link, no `blocked_by`, no edit to an existing Issue.** Edits are applied and the list shown again
only when they are substantial.

After approval, file in dependency order with Steps 5–6.5. For an existing open Epic that
gains a child, append the approved `- [ ]` items to the end of its `## 受入条件` section —
heading and form unchanged, every other line of the body as it was. An Epic without that
section (filed before it existed, by `gh-batch-runner`, or by hand) gets a new
`## 受入条件` section just above its `## 子 Issue` (or `## まとめて対応する Issue`) list, or
above the closing `---` when it has neither — say so in the list, since it adds what a
downstream orchestrator will read. Write the body
back (`gh issue view <epic> --json body --jq .body` to read it, `gh issue edit <epic>
--body-file <file>` to write it). Then record each approved
`blocked_by` link — the REST **integer id** of the blocker, with `-F`:

```bash
blocker_id=$(gh api repos/{owner}/{repo}/issues/<blocker-number> --jq .id)
gh api -X POST repos/{owner}/{repo}/issues/<blocked-number>/dependencies/blocked_by -F issue_id="$blocker_id"
```

Label each Issue with its Step 2 type (`epic` for an Epic) and add no other label —
in particular, never a label that starts automated work (`ai:ready` or the like): a
person adds that. Hand off with the list of what was filed and what was skipped.

## Key Principles

- **Fill gaps, don't add ceremony.** The author writes a loose *What*; the skill supplies
  Done / Out-of-scope / constraints. Never push writing work back onto the author.
- **Done must be checkable.** A Done condition that can't be judged by a test, a check, or
  a fresh reviewer is a weak contract. Prefer conditions that map onto existing CI checks.
  Describe behavior, not means.
- **Split only on a signal, Epic only to ship together.** A large intent squeezed into one
  Issue blurs its Done and Out of scope; but splitting is offered, never imposed, and an
  Epic means "these ship together", not "this is big".
- **Out of scope is the highest-leverage field.** Most hand-written Issues omit it, and
  its absence is what lets an agent quietly cross boundaries. Always propose one.
- **Approval, not authorship.** The user approves or edits a draft — this keeps their
  input cost at roughly the same 30 seconds as writing a rough Issue by hand.
- **Never file without confirmation.** Consistent with `gh-issue-planner` and
  `report-to-issues`: no side effects before the user says yes.
- **From a requirements document, only the current stage** — and only what is not already
  an Issue. One list, one approval, then filing
- **`## 受入条件` on a drafted Epic is read downstream.** Its heading and `- [ ]` form never change
- **Stay in your lane.** No investigation, no plan, no code. Hand off to
  `gh-issue-planner`.
