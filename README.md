# Gingerwrite

A native macOS app for writing novels and becoming a better writer.

Gingerwrite will provide a quiet place to write, organize a manuscript into acts and chapters, check spelling, and work toward a realistic word-count deadline. Over time, it will help writers understand their prose through detailed, local analysis.

**The writer writes the book.** Gingerwrite will never generate prose, continue a scene, rewrite a paragraph, or imitate another writer. Future machine learning will identify patterns and explain potential improvements while leaving creative decisions with the author.

The project is currently in the planning stage. This repository contains the product direction and implementation plan; there is no runnable application yet. The feature descriptions below describe intended behavior.

## First release

| Area | Intended experience |
| --- | --- |
| Manuscript organization | Create novels with ordered acts and chapters. Rename, reorder, and move chapters between acts. |
| Writing | Write one chapter at a time in a responsive native editor with undo/redo, selection, copy/paste, find, and reliable autosave. |
| Spelling | Use native macOS spelling checks, with suggestions and ignore/learn controls. Corrections remain the writer's choice. |
| Writing goals | Set a final manuscript word count and finish date. See current progress, words remaining, and the required daily pace, recalculated when writing or missing days. |
| Appearance | A beautiful, minimal interface with light, dark, and system appearance. Use DM Mono for the manuscript and app-controlled UI text. |
| Local storage | Keep manuscripts and goals in SQLite on the Mac. Writing must work without an account, server, or internet connection. |
| Ownership and recovery | Reopen safely after quitting, make recoverable backups, and export a manuscript as plain text. |

The initial editor stores plain text. Rich formatting, scenes, character databases, collaboration, cloud sync, and publishing layouts are outside the first release.

## Writing goals that adapt

A goal means **finish with a total of X manuscript words by date Y**. Existing words count toward the target.

```text
words_remaining = max(0, target_words - current_manuscript_words)
required_daily_pace = ceil(words_remaining / remaining_calendar_days)
```

Remaining days include today and the deadline date, measured in the novel's selected time zone. For example, 20,000 words remaining over 10 days means 2,000 words per day. After a missed day, 20,000 words over 9 days becomes 2,223 words per day.

The pace updates as the manuscript changes. A completed goal shows zero remaining; an unfinished goal past its deadline shows an overdue state and invites a new deadline. Titles do not count toward the manuscript total. The detailed rules and edge cases are specified in [PLAN.md](PLAN.md#writing-goal-behavior).

## Product principles

- **Protect the manuscript.** Saving, recovery, and export are core functionality.
- **Keep writing comfortable.** Typography, spacing, keyboard behavior, and responsiveness matter more than adding controls.
- **Stay native.** Build a macOS application with native controls and text editing.
- **Keep the writer in control.** Feedback is optional, explainable, dismissible, and never silently changes prose.
- **Keep manuscript data local.** Future analysis should run on the device. Manuscripts are not telemetry or training data.
- **Build incrementally.** Start with a small application and introduce analysis infrastructure when a real feature needs it.

## Technical direction

| Concern | Proposed approach |
| --- | --- |
| Application | Swift and SwiftUI for the window, navigation, settings, and supporting views. |
| Editor | AppKit `NSTextView`, hosted in SwiftUI using `NSViewRepresentable`, for native text editing and spelling integration. |
| Persistence | SQLite with explicit migrations, transactions, and a small persistence layer. |
| Core logic | Plain Swift types for manuscript structure, word counts, and goal calculations. |
| Typography | Bundle DM Mono and its license so the font is available offline. Preserve native system dialogs and provide glyph fallback where needed. |
| Future analysis | Deterministic rules first; evaluate Apple's Natural Language and Core ML for local linguistic processing and non-generative models. |

These are project decisions, not an existing implementation. Apple's [text-view documentation](https://developer.apple.com/documentation/appkit/nstextview) and [SwiftUI AppKit integration API](https://developer.apple.com/documentation/swiftui/nsviewrepresentable) support the proposed editor approach. DM Mono is available from its [upstream font repository](https://github.com/googlefonts/dm-mono).

Chapter text will remain authoritative. Future paragraph, sentence, token, and text-span analysis will be derived from identified revisions of that text. This allows granular findings without making a database row for every word the foundation of the editor.

macOS is the only initial platform. Keep text and domain logic independent of UI frameworks where practical, but do not build a cross-platform UI or compatibility layer before another platform is needed.

## Future direction

After the writing experience is dependable, add capabilities in this order:

1. Granular paragraph, sentence, token, and range analysis with reliable highlighting.
2. Grammar and usage checks, with explanations and explicit acceptance of local corrections.
3. Active/passive voice identification, repetition, sentence structure, and prose statistics.
4. A thesaurus with definitions, sense distinctions, and deliberate word replacement.
5. Local machine learning for descriptive style analysis and useful, evidence-based suggestions.

Intelligent suggestions mean observations such as “this paragraph repeats this word” or “this sentence may use passive voice,” with the relevant passage highlighted. They do not mean generated replacements. Style feedback should respect dialogue, dialect, genre, and intentional rule-breaking.

## Roadmap and development

[PLAN.md](PLAN.md) contains the architecture, data model, goal rules, milestones, acceptance criteria, testing strategy, and documentation schedule.

The first implementation milestone will create the Xcode project, select and record the supported macOS/Xcode versions, and add verified build and test instructions here. Development will require a Mac and Xcode; no setup commands are available yet.

The first release is ready when someone can create a novel, organize it, write comfortably, check spelling, follow an adaptive goal, quit and reopen without losing saved work, and export or recover their manuscript entirely offline.
