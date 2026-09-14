# Native foundation (M0)

Decision: SwiftUI shell with one AppKit `NSTextView` per chapter editing session, explicitly created
with `usingTextLayoutManager: true` (TextKit 2). Never access `layoutManager`, which can trigger
TextKit 1 fallback. Selection, spelling, find, input composition, and editing use native facilities.
Each editor owns its own UndoManager; reopening a chapter starts a fresh undo session. Autosave
never assigns the text view's string.

Minimum deployment: macOS 15.0, to opt out of Writing Tools without an unsupported-version fallback.
Build toolchain verified: Xcode 26.6 (17F113), Swift 6.3.3, macOS SDK 26.5. Swift 5 language mode
with complete concurrency checking. Debug builds compile for arm64 and x86_64. Runtime validation is
on macOS 26.5.1, Apple M3 MacBook Air, 24 GB RAM; Intel and macOS 15 still need the M4 release
matrix.

TextKit 1 was considered but not selected: the TextKit 2 spike retained native undo, selection,
marked text, and rendering attributes on a 50,000-word chapter. See [testing](../testing.md) for
measurements and limits. Apple documents the [explicit TextKit
configuration](https://developer.apple.com/documentation/appkit/nstextview/init(frame:textcontainer:)).
API availability is also checked against the installed SDK headers.

DM Mono Regular is bundled and registered per process, with native glyph fallback. Writing Tools and
inline prediction are disabled in chapter editors and the shared editor used by title/goal text
fields. Smart substitutions are disabled; automatic spelling correction is opt-in. Find is the
native current-chapter find bar.

The Xcode app and hosted XCTest target are checked in. A dependency-free Python script regenerates
the small project when adding files. A Swift package builds the same sources and tests for
convenient command-line development. Neither requires dependency downloads.
