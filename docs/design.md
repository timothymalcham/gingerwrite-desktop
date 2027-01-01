# Writing interface

The manuscript and editorial headings use bundled Spectral (Regular, Italic, Medium, SemiBold) with
native glyph fallback. Chrome labels, tabular counters, and system dialogs retain native macOS
typography. The SIL Open Font License is bundled with the fonts.

A 250-point typographic outline holds novels, acts, and chapters without decorative folder or file
icons. A 280-point inspector uses a full-width editorial tab bar for goals, spelling, and chapter
statistics. Both sidebars can be resized by dragging their edges, within bounds that preserve a
usable writing area. The main writing area keeps a comfortable editorial measure. Focus mode hides
both sidebars and the window toolbar, adds quieter margins around the manuscript, and leaves only
the writing canvas visible. Moving the pointer into the top 38 points fades in a compact bar with
the native window controls, chapter title, and an exit control. The bar stays visible when the
pointer leaves and hides when writing or scrolling resumes. Press Escape or ⇧⌘F to return without
revealing it. Each sidebar can also be hidden independently outside Focus mode.

Adaptive warm editorial colors provide warm charcoal/obsidian dark surfaces and warm archival paper
light surfaces, subtle tonal separation without divider lines, warm ink text, and a restrained
ginger accent for active indicators, the insertion point, and text selection. The window toolbar blends seamlessly
with the column surfaces without a titlebar separator. The selected chapter has a subtle warm wash,
a leading accent hairline, and the accessibility selected trait. Save errors include text and an
icon. System, Light, and Dark are selectable in Settings. Manuscript text defaults to 18 points, 1.5 line height (via `lineSpacing` so the insertion point
matches natural text height on both text and blank lines), a 1.25-em first-line indent, no added
space between consecutive paragraphs, zero tracking, and left alignment. Its centered writable
measure is capped at 80 average characters inside a full-width scroll canvas without visible
scrollbars. A centered Spectral
chapter heading uses the chapter title from the outline and scrolls with the body. It starts below a
64-point top inset, increased to 80 points in Focus mode; the body follows with three ems of space.
Rename the chapter in the outline to update this heading. The heading is separate from the
plain-text body and its word count. Existing body text, including manually typed titles and blank
lines, is preserved; no markup or tabs are inserted. Writing size ranges from 12–30 points; the
measure, line height, and indentation scale with it. No app animation depends on motion settings.

The editor, title and target fields, outline actions, and save status have accessibility labels.
Standard native copy/paste, undo/redo, selection, spelling menus, and find are retained.
Previous/Next Chapter commands offer keyboard navigation in addition to the outline. Use native
keyboard focus settings for tab traversal of all controls. VoiceOver release validation across
supported macOS versions remains part of M4.

Chapter openings and paragraphs immediately following a blank scene-break line are flush left. When
the opening paragraph wraps onto two or more lines, the first letter is displayed as a two-line
Spectral drop cap, with body text wrapping tightly beside it; short single-line openings remain
normal flush-left prose without extra vertical spacing, and consecutive paragraphs retain their
1.25-em first-line indent. The original letter remains in the plain-text buffer for editing,
copying, search, and word counts. The first chapter by position in each act displays the act's title
above its chapter heading, in tracked uppercase Spectral. This label follows act renames and chapter
moves or reordering.
