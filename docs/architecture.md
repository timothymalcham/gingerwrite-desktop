# Architecture

`GingerwriteApp` constructs an `AppModel`, its `LibraryStore`, and `SaveCoordinator`. The shell uses
SwiftUI; `NativeEditor` hosts AppKit TextKit 2. Domain types and the goal calculator are ordinary
Swift values. Persistence owns SQL and filesystem recovery. No networking or analyzer participates
in writing.

## Editing and saving

The active editor owns its buffer, native undo manager, selection, composition, generation counter,
and saved chapter revision. Its session UUID changes whenever a chapter opens, including restoring
the same chapter ID. SwiftUI updates change preferences and editability, never replace the
manuscript string.

Each edit schedules a 500 ms debounce and a two-second maximum interval. During marked-text
composition, saving waits for committed input. A single shared flush task serializes overlapping
save requests and installs commits before resolving callers. Edits arriving during a save are
committed on the next loop. A stored body that exactly matches a retried write returns its revision
without adding daily progress again; a different stale write is rejected.

The database transaction updates body, revision, cached count, count algorithm version, timestamps,
and net daily progress. Only a completed commit produces “Saved.” Errors leave the buffer and
chapter identity intact, expose Retry Save and Export Buffer, and prevent switching or termination.
Native window close is intercepted so a failed final save keeps the window visible.

Structural operations first flush the editor and disable editing. Each action returns its intended
selection to one reconciliation path, which loads the required library summary and selected document
before publishing either. Failed reconciliation retains the previous buffer for export and keeps
editing disabled until Reload Library succeeds. Background refresh cannot supersede this required
read. Renaming and reordering preserve the editor session; switching and restoration create a fresh
editor with independent undo ownership, including restores with unchanged IDs and revisions.
Explicit save, switches, orderly quit, and sleep notifications request a flush. A forced quit or
power loss can lose edits since the last commit; in-progress IME input is not committed
automatically.

New novels are created from a naming sheet. An optional Markdown or DOCX source is read before the
structural operation begins, then its editable text and cached count are inserted in the same
transaction as the novel, default acts, and first chapter. Import is a copy: source files are never
modified or kept as the live manuscript. Imported words establish the manuscript baseline and do not
count as writing progress for the import day.

Backup and export share the flush-and-report path but do not reconcile selection. Their failures and
cancellations leave library readiness and the native editor session intact, preserving undo history.

## Resuming writing

Local UserDefaults remember the last active novel and each novel's last chapter and UTF-16 cursor
or selection range, scoped to the library path. Launch and novel switching restore that chapter,
reveal its act in the outline, and scroll the editor to the saved selection. Selection changes and
committed typing update this UI state; marked text is excluded. Stale editor sessions cannot replace
the current location. Missing novels or chapters fall back to the first available item, and offsets
are clamped to the current body. This UI state does not change the database schema or travel with
manuscript backups.

## Concurrency and counts

The UI and save coordinator are main-actor isolated. One dedicated serial queue opens, migrates,
reads, writes, backs up, and restores SQLite. No open transaction awaits asynchronous work.
Active-buffer counting uses one worker with at most one computation in flight and the latest pending
text snapshot. Bursts replace the pending request; opening another chapter clears it and invalidates
any in-flight result. Counting runs off the main actor and is accepted only for the current editing
generation. Persisted counts are computed again inside the save transaction against the last
committed body.

Live novel totals replace the active chapter's committed count with its buffer count. The library
contains chapter summaries without bodies. Routine refreshes read metadata and counts; opening a
chapter loads its document, and export loads bodies for only the requested novel. A library refresh
follows saves and structural actions. Background refresh generations discard superseded reads and
are invalidated when a save commits or a structural operation begins.

Persistence decodes records through shared throwing decoders used by both normal reads and restore
validation. Missing or malformed fields are errors, not forced unwraps or zero defaults. Daily
progress is decoded before use, rather than passed through SQLite's permissive aggregate coercion.
Scalar queries require exactly one valid integer; intentional defaults are expressed in SQL.

## Calendar and lifecycle

The goal calculator takes an explicit `Date` and `Calendar`. Each novel retains its chosen time
zone. Refresh wakes at the next midnight or within a minute for system-clock changes, and
immediately on resume. No background app or daemon is required: opening after absence calculates
from the current date.

Automatic backups run on launch, every 15 minutes, and orderly quit. Failures are visible. Hosted
tests skip normal application startup so they do not open the author's library.
