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

Semantic system colors provide light/dark text backgrounds, text, secondary text, separators,
insertion point, and selection. The selected chapter has both a background and the accessibility
selected trait. Save errors include text and an icon. System, Light, and Dark are selectable in
Settings. Writing size ranges from 12–30 points; line and paragraph spacing scale with it. No app
animation depends on motion settings.

The editor, title and target fields, outline actions, and save status have accessibility labels.
Standard native copy/paste, undo/redo, selection, spelling menus, and find are retained.
Previous/Next Chapter commands offer keyboard navigation in addition to the outline. Use native
keyboard focus settings for tab traversal of all controls. VoiceOver release validation across
supported macOS versions remains part of M4.
