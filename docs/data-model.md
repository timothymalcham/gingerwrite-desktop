# Library format and ownership

The live library is `~/Library/Application Support/Gingerwrite/Library.sqlite`. Keep it on local
storage. Do not move the live database into a cloud-sync or network folder. Exports and standalone
backups can be moved freely. UI preferences live in UserDefaults under `app.gingerwrite.desktop`.

Schema version 2 is defined in `LibraryStore.schema` and recorded in SQLite `user_version`. Schema
changes are forward-only. Migrations preserve a verified pre-migration copy (`before-migration-*.sqlite`)
and apply schema updates transactionally; unknown existing tables and newer versions are refused.
Upgrading from schema version 1 adds `chapter_progress` and recovers same-day edited chapters for
any negative or zeroed v1 progress rows. Valid version 1 backups remain restorable and migrate
forward during restore. A future schema change must add an ordered migration and fixtures before
incrementing this version.

| Table | Ownership and constraints |
| --- | --- |
| novels | UUID primary key, title, language, calendar time zone, UTC created/updated timestamps |
| acts | UUID, novel foreign key with cascade, title, integer position, timestamps; unique novel/position |
| chapters | UUID, act foreign key with cascade, title, position, exact body, nonnegative revision and word count, count version, timestamps; unique act/position |
| goals | UUID, unique novel foreign key, positive target, deadline as YYYY-MM-DD, timestamps |
| progress | novel foreign key, calendar date, historical time zone, daily committed total; unique novel/date/zone |
| chapter_progress | novel and chapter foreign keys with cascade, calendar date, historical time zone, nonnegative per-chapter daily committed words; unique chapter/date/zone |

Parent/position uniqueness also creates indexes for ordered lookups. Reordering assigns temporary
negative positions before final positions inside one transaction. Positions may have gaps after
deletion or movement; their numeric order remains authoritative. Chapter moves are restricted to the
same novel. Deleting a nonempty act requires explicit inclusion of chapters or moving them first. UI
deletions always show confirmation.

Only exact body changes increment content revision. Names and order are excluded from counts and
revision changes. Body strings are bound to SQLite with explicit UTF-8 lengths, preserving embedded
NULs, line breaks, and Unicode normalization. Cached word counts are reproducible. Recounting old
algorithm versions changes caches without recording new writing or altering text revision.

## Backup and restore

Automatic copies live in the adjacent `Backups` folder. Seven are retained, rotating only after a
new backup succeeds and validates. Copies are written inside a temporary sibling directory, verified
and closed, then moved to their final filename. Failed copies are cleaned up; interrupted staging
directories are excluded from backup rotation. User-requested backups use a fresh chosen filename.
They include goals, progress, order, metadata, and chapter text; there are no analysis tables yet.

Restoration rejects malformed files, foreign-key errors, unsupported schemas, invalid goals/time
zones, and inconsistent current-version counts. It stages a verified standalone database, preserves
the current database as `before-restore-<UUID>.sqlite`, closes the live connection, removes old
sidecars, replaces the main file, and validates before reopening. If the live library was
unreadable, its main file and sidecars are retained together in `damaged-library-<UUID>`.
Pre-migration, pre-restore, and damaged-library copies are not automatically rotated. Remove them
deliberately when no longer needed.

Deleting writing from the live library does not erase retained backups. No application-level
encryption is claimed. macOS disk encryption and filesystem permissions remain the operating
system's responsibility.

Text export emits the novel title, acts, and chapters in order, separated by blank lines. Chapter
bodies are inserted verbatim without trimming or normalization. Headings/separators are additional
export text. Text export omits goals and database metadata.

Markdown and DOCX files can be imported while creating a novel. Markdown source text is preserved;
DOCX content is converted to plain editable text because chapter bodies are plain text. The imported
copy becomes the first chapter, named after the source file, and the original file is left unchanged.
