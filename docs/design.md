# Writing interface

The UI uses bundled DM Mono Regular with native glyph fallback. App-controlled labels, manuscript
text, and settings use the font; system menus, dialogs, and the native find bar retain OS
typography. The SIL Open Font License is bundled with the font.

A 250-point outline holds the novel picker, acts, chapters, and structural actions. The main writing
area caps at 880 points with 32-point horizontal insets. The title and save status sit above it;
counts and the optional goal summary sit below. Focus mode hides the outline, title, and footer; the
toolbar action remains available. The outline can also be hidden independently.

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
