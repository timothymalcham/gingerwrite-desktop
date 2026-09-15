# Gingerwrite quick start

1. Create a novel and give it a title. You can optionally import a Markdown or Word (`.docx`) file as
   the first chapter. Markdown source is preserved, while Word formatting is converted to editable
   plain text. Gingerwrite imports a copy and does not modify the original file.
2. Write in the main editor. “Saved” means the SQLite transaction committed. A short pause saves;
   continuous typing saves at most about every two seconds, except while composing marked text.
3. Add acts and chapters from the outline. Use the act menu or a chapter's context menu to rename,
   reorder, move, or delete. Deleting an act also deletes its chapters only after confirmation.
4. Set a total-word target and calendar deadline in the footer. See [counting and goal
   semantics](writing-goals.md).
5. Use File → Export Novel as Text for readable prose with ordered headings. Use Library Safety →
   Back Up for a complete library copy.

## Shortcuts

| Command | Shortcut |
| --- | --- |
| New novel | ⌘N |
| Save | ⌘S |
| Find in current chapter | ⌘F |
| Undo / redo | ⌘Z / ⇧⌘Z |
| Previous / next chapter | ⌥⌘↑ / ⌥⌘↓ |
| Focus mode | ⇧⌘F |
| Settings | ⌘, |

Focus mode hides both sidebars and the window toolbar, leaving a centered manuscript on a quiet
canvas. Move the pointer to the top edge to reveal the chapter title and exit button. The bar stays
visible after the pointer leaves, then hides when you type or scroll. Press Escape or ⇧⌘F to leave
Focus mode immediately. The revealed bar also provides the standard macOS window controls.

Settings controls appearance, writing size, spelling underlines, and optional automatic spelling
correction. Native spelling context menus provide suggestions and ignore/learn actions. Grammar,
Writing Tools, inline prediction, and smart punctuation substitutions are disabled. Rich paste
becomes plain text; the app does not restrict text you choose to paste.

The Goal inspector shows the current required daily pace beneath the progress bar's written and
target labels. It recalculates from the remaining manuscript words and calendar days as writing and
time progress.

## Save failures and recovery

If a save fails, keep the window open. The buffer remains in memory. Retry Save after resolving the
storage issue, or use Export Buffer to write the current chapter to another location. Chapter
switching and orderly quit wait for a successful save. Finish active input-method composition before
switching or quitting. A forced termination can lose changes since the last successful save.

Automatic backups run on launch, every 15 minutes, and orderly quit, retaining seven copies. Open
Library Safety → Show Local Library to find the library and adjacent Backups folder. Restore
replaces the **entire library**, including all novels and goals, after confirmation; it preserves a
pre-restore copy. Invalid backups are rejected. If the live library is damaged, the startup error
can be dismissed and Library Safety → Restore used with a healthy backup.

Deleted writing may remain in retained backups. Explicit and pre-restore copies remain until you
delete them yourself. For complete ownership and file-format details, see [data
model](data-model.md).

This development build has not completed M4 signing, notarization, or the full OS/accessibility
release matrix.
