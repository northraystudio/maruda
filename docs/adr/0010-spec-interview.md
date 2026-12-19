# 0010. Requirements are written by their own skill, and the code-derived spec gets another name

- Status: Accepted
- Date: 2026-12-20
- Issue: #112, #113, #114 (Epic #115)

## Context

maruda's cycle starts at an Issue. Nothing before it asked what the project is
for: `setup` asked for the name, the languages, the commands and the branches,
and wrote a CLAUDE.md with no word about the project's purpose. Every later step
— the drafter scoping an Issue, the planner choosing how far to build — had only
the Issue body to reason from.

In practice the owner writes a requirements document before anything else
(background, purpose, users and value, features, technology, constraints, open
decisions), refines it with an agent, and only then runs `setup`. Two of maruda's
sibling projects keep it at `docs/SPEC.md`.

`spec-doc` already wrote a file called `docs/spec.md` — the opposite document:
what the code *does*, read from the code. On a case-insensitive file system,
the macOS default, `docs/spec.md` and `docs/SPEC.md` are the same file, so
running `spec-doc` on a whole project overwrote the requirements.

## Decision

- **A new skill, `spec-interview`, writes the requirements**, not `setup`.
  Requirements are refined many times over a project's life; setup is done
  once. Kept apart, the document can be revisited without re-running the
  installer. The skill follows the drafter's contract one level up: it proposes,
  the user approves, it asks only about what is missing, thin or
  contradictory, and it writes nothing before approval. "Not decided yet" is
  recorded under its own section, never forced and never guessed.
- **`setup` reads the document and asks for confirmation instead of
  answers.** A requirements document is the user's own statement of intent, so
  drawing proposals from it is not the auto-detection setup refuses (inferring
  from `go.mod` and the like). Every proposal is still confirmed, anything the
  document leaves open is still asked, and setup works as before when there is
  no document. The generated CLAUDE.md gets a short Project section — a few
  lines of purpose and the document's path, never a copy of it.
- **`spec-doc` writes `docs/SPEC_FROM_CODE.md`** (and
  `docs/SPEC_FROM_CODE.<module>.md`). The name says where the content came from.
  Output of older versions is renamed only after approval, and only when its
  name matches exactly, case included, and its content is spec-doc's own
  (`# Specification:` then `> Last Updated: … | Scope: …`). `spec-interview`
  stops on such a file rather than treat it as requirements.

## Consequences

- One more user-facing command (`/maruda:spec-interview`): released as 0.10.0.
- Users who generated `docs/spec.md` with an older `spec-doc` are offered a
  rename on the next run; nothing moves without their approval.
- The requirements document is also where an orchestrator (for example
  maruda-office) can find the project's intent; maruda does not define that use.
- No new marker: spec-doc's output is recognised by the two lines it has always
  started with.
