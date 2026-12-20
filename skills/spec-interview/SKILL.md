---
name: spec-interview
description: "Turn a project's rough idea into its requirements document through a short interview — background and problem, purpose, what it should do, how, who gets what value, main features, scope and what is not built, done criteria, technology, development environment, constraints, cautions, and open decisions — written to docs/SPEC.md (or a file the user names) only after the draft is approved. Given an existing file, reads it and asks only about what is missing, thin or contradictory. Use before setting up a new project, or whenever the project's intent needs writing down or tightening. Triggers: 仕様を固めたい, SPEC.mdを作って, 企画を詰めたい, 要件を整理して, SPEC.mdの足りないところを聞いて, 'write the spec', 'draft SPEC.md', 'interview me for the requirements', '/maruda:spec-interview'. Does NOT read code to fill the document (that is spec-doc), file Issues (gh-issue-drafter) or set up the project (setup)."
---

# Spec Interview

## Overview

A project's intent — why it exists, for whom, what it must and must not do — is the
context every later step reasons from: the CLAUDE.md that setup writes, the Issues the
drafter scopes, the plans the planner proposes. When nobody writes it down, each of those
steps guesses it again from an Issue body.

This skill writes it down with the user. The user brings a rough idea, or a file they
already started; the skill proposes the rest, asks only about the gaps, and writes the
document once the user approves it. **The user approves; they do not author** — the same
contract as `gh-issue-drafter`, one level up.

**What this document is not.** `spec-doc` writes `docs/SPEC_FROM_CODE.md`: what the code
*does*, read from the code. This skill writes what the project is *meant* to be, from the
people who decide it. The two never share a file.

## Inputs

- **A file** the user names (any name, any language). It is read, never replaced wholesale.
- **No file:** the default target is `docs/SPEC.md`. If it exists, it is the input.
- **A rough intent** in the request ("a tool that…") — used as the starting draft.

## The sections

Every document carries these sections, in this order. Write the headings in the user's
language; the English names here are only for reference.

| # | Section | What it answers |
|---|---|---|
| 1 | 背景・課題 (Background and problem) | What is wrong today, and for whom |
| 2 | 目的 (Purpose) | What changes when this exists |
| 3 | 実現したいこと (What it should achieve) | The outcomes, in observable terms |
| 4 | 実現方法 (How) | The approach, at the level of a design direction |
| 5 | 誰に何の価値を提供するのか (Who gets what value) | Each kind of user and what they get |
| 6 | 主な提供機能 (Main features) | The features, in priority order |
| 7 | スコープ (Scope) | What this stage is — PoC, prototype, MVP or a release for customers — what it builds, and what it deliberately does **not** build |
| 8 | 完了条件 (Done criteria) | What must be true to call this stage finished, in terms a person or a check can judge |
| 9 | 利用技術 (Technology) | Languages, frameworks, services — and why |
| 10 | 開発環境 (Development environment) | Where and how it is built, tested and run |
| 11 | 制約 (Constraints) | Fixed limits: budget, deadline, platform, law, existing systems |
| 12 | 留意点 (Cautions) | Risks and things easy to get wrong |
| 13 | 未決定事項 (Open decisions) | What is not decided yet, and what it depends on |

**Scope and done criteria belong to a stage.** A project does not start as a product
for customers: a PoC proves one question, a prototype shows a flow, an MVP serves its
first users. Ask which stage the document is for, and write sections 7 and 8 for that
stage — "not built in this stage" is a valid entry, and it is what `gh-issue-drafter`
turns into an Issue's out of scope. When the project moves to the next stage, the user
revises these two sections; the rest usually stays.

A file the user brought may have more sections, or name these differently. Match by
meaning; keep the user's own headings and extra sections as they are.

## Workflow

### Step 1: Find the target and make sure it is a requirements document

1. Take the file the user named, else `docs/SPEC.md`.
2. If it exists, read it. **Stop if it is code-derived output of `spec-doc`** — a file
   that starts with a `# Specification:` title followed by a `> Last Updated: … | Scope: …`
   line. Say what it is and why it is not a requirements document. On a case-insensitive
   file system (the macOS default) the lowercase `spec.md` that spec-doc wrote into `docs/` before
   0.10.0 *is* `docs/SPEC.md`: suggest running `/maruda:spec-doc` to rename it to
   `docs/SPEC_FROM_CODE.md` first, or naming another file for the requirements.
3. If nothing exists and the request carries no intent, ask for it in one line —
   "何を作りたいですか？（荒くて構いません）" — and nothing else.

### Step 2: Read it against the sections

For each of the 13 sections, decide one state:

| State | When |
|---|---|
| **filled** | It answers the question concretely enough to act on |
| **thin** | It exists but a later step could not act on it (one word, a slogan, "TBD" with no owner) |
| **missing** | Not there |
| **contradictory** | It disagrees with another section (e.g. the technology in 9 cannot meet a constraint in 11, or a done criterion in 8 needs a feature section 7 leaves out) |

Do not read the code to decide or to fill anything: a requirements document records what
people decided, and the code is not a decision. If the repository has code and the user
wants it described, that is `spec-doc`.

### Step 3: Ask only about the gaps

Ask about **thin, missing and contradictory** sections only — never re-ask what the
document already answers. For each question, propose an answer the user can accept, so
the user's job is approving, not writing.

When a structured question tool (e.g. AskUserQuestion) is available, use it within its
contract: at most 4 questions per call, every question with 2–4 options, option 1 the
proposed answer marked "(Recommended)" when you have one, custom answers via the tool's
own "Other". Ask in rounds — the most fundamental sections first (1–3 and the stage in 7 before 9–10),
because their answers change the proposals for the rest. If the tool is unavailable or
fails, ask the same questions as plain text and wait.

**"Not decided yet" is an answer.** Do not push the user to decide in the interview.
Record it under 未決定事項 with what it depends on, and leave the section that needs it
pointing there. Never leave a section empty and never fill it with a guess.

### Step 4: Show the draft, then write

Show the whole document — the user's existing text unchanged, the new and changed parts
marked — and ask for approval. **Write nothing before the user approves.**

- Existing text is changed only where the user approved that change. Resolving a
  contradiction changes existing text, so it is always shown as a change.
- Write the file the user named, or `docs/SPEC.md`. Create `docs/` if needed.
- After writing, report the path and the sections still listed under 未決定事項.

### Step 5: Hand off

Offer the next step in one line, without starting it:

- No harness yet → "続けて `/maruda:setup` で環境を作りますか？ 仕様から答えの案を作るので、確認だけで進みます。"
- Harness already installed → `/maruda:gh-issue-drafter` can file this stage's scope as
  Epics and Issues from the document (and the open decisions as Issues), after one approval.

## Key Principles

- **Approval, not authorship.** Propose answers; the user approves or edits them
- **Ask only about the gaps** — thin, missing, contradictory. A filled section is not re-asked
- **Nothing is written before approval**, and existing text never changes without it
- **"Not decided yet" is recorded, not forced** — 未決定事項 is a section, never a blank
- **Never fill a section from the code.** Code-derived description is `spec-doc`'s, in
  `docs/SPEC_FROM_CODE.md`; this skill stops on such a file instead of treating it as
  requirements
- **Stay in your lane.** No Issues (`gh-issue-drafter`), no plans (`gh-issue-planner`),
  no harness (`setup`)
