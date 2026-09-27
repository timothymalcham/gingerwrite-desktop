# Domain docs

Gingerwrite uses a single context: the root `CONTEXT.md` glossary and the existing
`docs/decisions/` ADR directory. Use these locations when skills refer to domain docs; do not
create a second ADR directory or a context map for this single-app repository.

## Before exploring

1. Read `CONTEXT.md` for domain vocabulary.
2. Read relevant ADRs in `docs/decisions/`, especially `001-native-foundation.md` for editor work
   and `002-local-sqlite.md` for persistence and recovery.
3. Read the behavior documents for the area being changed:
   - `docs/architecture.md`: editing, autosave, concurrency, imports, and lifecycle.
   - `docs/data-model.md`: manuscript ownership, schema, migration, backups, restore, and export.
   - `docs/writing-goals.md`: word counting, deadlines, pace, and daily progress.
   - `docs/design.md` and `docs/user-guide.md`: the native writing experience.
   - `docs/testing.md`: verification evidence and outstanding release qualification.
   - `PLAN.md`: roadmap and milestone acceptance criteria.

If an optional future document does not exist, proceed without creating a placeholder. Create
new documents only when there is an agreed term, decision, specification, or research finding to
record.

## Writing and consuming docs

Use the glossary's terms consistently in issues, interfaces, tests, and explanations. Keep
`CONTEXT.md` a domain glossary, without implementation plans or technical architecture details.
Update the relevant behavior document when behavior changes; link to it rather than copying it
into several documents.

Keep ADRs in `docs/decisions/` with the existing three-digit sequence, such as
`003-<decision>.md`. Record meaningful, difficult-to-reverse trade-offs and their rationale.
Surface conflicts with an existing ADR explicitly before proposing a replacement decision.

Project constraints remain authoritative: manuscripts stay local, the writer supplies the prose,
and native editing behavior and recoverability must be preserved.
