# Writing interface

The UI uses bundled DM Mono Regular with native glyph fallback. App-controlled labels, manuscript
text, and settings use the font; system menus, dialogs, and the native find bar retain OS
typography. The SIL Open Font License is bundled with the font.

A 270-point outline holds novels, acts, chapters, and structural actions. A 300-point inspector
holds goals, spelling, and chapter statistics. Both sidebars can be resized by dragging their
separators, within bounds that preserve a usable writing area. The main writing area keeps a
comfortable readable measure. Focus mode hides both sidebars and the window toolbar, adds quieter
margins around the manuscript, and leaves only the writing canvas visible. Moving the pointer into
the top 38 points fades in a compact bar with the native window controls, chapter title, and an exit
control. The bar stays visible when the pointer leaves and hides when writing or scrolling resumes.
Press Escape or ⇧⌘F to return without revealing it. Each sidebar can also be hidden independently
outside Focus mode.

Adaptive colors provide light/dark text backgrounds, text, secondary text, separators, insertion
point, selection, and a distinct window-toolbar surface. The selected chapter has both a background
and the accessibility selected trait. Save errors include text and an icon. System, Light, and Dark are selectable in
Settings. Manuscript text defaults to 17 points, 1.55 line height, a 1.5-em first-line indent,
no added space between paragraphs, zero tracking, and left alignment. Its centered writable measure is capped at 75
monospaced characters. A centered chapter heading uses the chapter title from the outline and scrolls with the body.
It starts below a 64-point top inset, increased to 80 points in Focus mode; the body follows
with three ems of space. Rename the chapter in the outline to update this heading.
The heading is separate from the plain-text body and its word count. Existing body text,
including manually typed titles and blank lines, is preserved; no markup or tabs are inserted.
Writing size ranges from 12–30 points; the measure, line height, and indentation scale with it. No app animation depends on motion settings.

The editor, title and target fields, outline actions, and save status have accessibility labels.
Standard native copy/paste, undo/redo, selection, spelling menus, and find are retained.
Previous/Next Chapter commands offer keyboard navigation in addition to the outline. Use native
keyboard focus settings for tab traversal of all controls. VoiceOver release validation across
supported macOS versions remains part of M4.

Chapter openings are flush left. The first letter is displayed as a two-line drop cap, with
body text wrapping beside it; subsequent paragraphs retain their 1.5-em first-line indent.
The original letter remains in the plain-text buffer for editing, copying, search, and word counts.
A short opening reserves enough height for the drop cap before the next paragraph begins.
The first chapter by position in each act displays the act's title above its chapter heading,
in smaller type. This label follows act renames and chapter moves or reordering.
