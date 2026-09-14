# Local SQLite library (M0–M1)

Decision: one local library at `~/Library/Application Support/Gingerwrite/Library.sqlite`, using the
system SQLite C API. No ORM, package dependency, backend, account, or custom document format. One
concrete owner serializes all connection access on a dedicated DispatchQueue. Transactions are
synchronous inside that queue and never span an await. Runtime SQLite on the reference Mac: 3.51.0.

Use prepared statements with explicit byte lengths, bound values, foreign keys, WAL, synchronous
FULL, and a three-second busy timeout. Exact UTF-8 bodies are authoritative. Swift String canonical
equivalence is deliberately not used for change detection.

Backups use SQLite's online backup API and are integrity checked. Restoration validates schema and
counts, stages a complete standalone backup, preserves the current library, closes its connection,
replaces the file, then validates and opens the replacement. If the original cannot open, preserve
its raw database and sidecars in a separate recovery folder. Rotating automatic backups retain seven
copies; explicit and pre-restore copies are retained until the author removes them.

A package such as GRDB was considered but would add a dependency without simplifying this small
fixed schema enough to justify it. SQL stays in Persistence. Additional read connections and
analysis tables are deferred until measured need.
