# Using the Matt Pocock skills

## Installation

The 25 stable engineering and productivity skills from
[mattpocock/skills](https://github.com/mattpocock/skills) are installed for this user's Codex in
`~/.codex/skills/`. Experimental and miscellaneous skills are outside this installation.
The upstream `agents/openai.yaml` invocation policies are preserved.

Installed revision: `c55ee46073ed923f86ce59a5eb3b6d895095d1b7` (27 September 2026).
This is a pinned copy; it does not update automatically. To update, ask Codex's `skill-installer`
to inspect the latest stable suite and replace these installed skills deliberately. Preserve any
local skill edits and the repository configuration in this directory.

This checkout contains the project configuration, not the globally installed skill files. On a new
machine, ask Codex to install the stable suite from that repository using `skill-installer`, then
read the configuration here. Re-run `setup-matt-pocock-skills` when switching issue trackers or
restarting the configuration.

## Choosing a workflow

Invoke a skill by name in Codex, for example `$ask-matt` or `$grill-with-docs`. The `/skill-name`
notation in upstream instructions refers to the same skills. When an upstream instruction says
to call the Skill tool, read and follow the named skill's installed `SKILL.md` using Codex's
available tools.

| Need | Start with |
| --- | --- |
| Choose the right skill for a task | `$ask-matt` |
| Clarify a feature and its domain language | `$grill-with-docs` |
| Capture an agreed change as a spec | `$to-spec` |
| Divide a spec into small, verifiable tickets | `$to-tickets` |
| Implement a spec or tickets | `$implement`, using `$tdd` at agreed boundaries |
| Diagnose a difficult failure | `$diagnosing-bugs` |
| Review a change against standards and intent | `$code-review` |
| Evaluate architectural improvements | `$improve-codebase-architecture` |
| Plan an effort spanning several sessions | `$wayfinder` |
| Evaluate incoming issues | `$triage` |
| Preserve context for a later session | `$handoff` |

Use the smallest workflow that fits the task. Existing repository instructions and the user's
current request govern how the skills are applied.

## Gingerwrite feedback loops

- Read [domain documentation rules](domain.md) and the relevant behavior specification first.
- For test-driven changes, identify and agree the relevant boundary before writing tests. Existing
  examples include `GoalCalculator` and `WordCounter` in `DomainTests`, `LibraryStore` in
  `PersistenceTests`, save/editor behavior in `EditorTests`, and app workflows in `AppModelTests`
  and `WordCountSchedulingTests`. Choose only the boundaries needed for the change.
- Run a focused suite with, for example,
  `swift test --filter GingerwriteTests.DomainTests`. Restricted environments can use the local
  cache configuration in the root README and `--disable-sandbox`.
- Work in small behavior slices: a failing regression test, the minimal implementation, then
  review. Expected values should come from the behavior specification rather than duplicate the
  implementation.
- Run `./scripts/verify.sh` before review. It checks Swift formatting, runs the package tests, and
  builds the unsigned macOS app. Regenerate the Xcode project after adding or removing Swift files.
- Exercise UI changes in the built native app. Follow [testing evidence and release
  limits](../testing.md) for hosted tests, spelling services, input methods, accessibility, and
  platform qualification. A package test pass does not establish those manual results.

Use isolated temporary libraries and synthetic manuscript fixtures. Keep real manuscript content,
local databases, backups, and credentials out of tickets, research artifacts, and commits.

Durable behavior specifications belong in `docs/`; decisions belong in `docs/decisions/`. Keep
`CONTEXT.md` a glossary. Save new research under `docs/research/<topic>.md` only when there are
findings to record, and link it from the relevant issue. Preserve `PLAN.md` as the product roadmap.
