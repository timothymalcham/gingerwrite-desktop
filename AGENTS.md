# Repository Guidelines

## Project Structure & Module Organization

Application code lives in `Sources/Gingerwrite/`, grouped by responsibility: `App/` contains the
SwiftUI application and window UI, `Editor/` bridges the native AppKit editor, `Persistence/` owns
SQLite access and migrations, and `Goals/` and `Manuscripts/` contain domain logic. Bundled fonts
and licenses live under `Resources/Fonts/`. XCTest suites are in `Tests/GingerwriteTests/` and
generally mirror these modules. Architecture decisions and behavior specifications live in `docs/`;
consult them before changing persistence, recovery, or writing-goal semantics.

## Build, Test, and Development Commands

- `./scripts/format.sh` formats Swift sources, tests, and `Package.swift`.
- `./scripts/format.sh --check` verifies formatting without edits.
- `swift test` runs the package test suite.
- `./scripts/verify.sh` performs the full formatting, test, and unsigned universal app build.
- `open build/Build/Products/Debug/Gingerwrite.app` launches the verified development build.
- `python3 scripts/generate-project.py` regenerates the checked-in Xcode project after adding or
  removing Swift files. Do not hand-edit generated project structure.

The project requires macOS 15 or newer and has no external package dependencies.

## Coding Style & Naming Conventions

Use four-space indentation and the checked-in `.swift-format` configuration. Prefer small,
explicit Swift types and native SwiftUI/AppKit APIs over new abstractions or dependencies. Use
`UpperCamelCase` for types, `lowerCamelCase` for properties and functions, and descriptive test and
action names. Keep domain logic independent of UI frameworks where practical. Preserve the plain
text editor’s native undo, selection, composition, and accessibility behavior.

## Testing Guidelines

Use XCTest and name tests `testBehaviorUnderCondition`, for example
`testBackupFailureAndSuccessPreserveEditorSession`. Add focused regression coverage for changed
behavior, especially autosave, migrations, Unicode, recovery, and goal calculations. Run
`./scripts/verify.sh` before requesting review. UI changes should also be exercised in the built app.

## Commit & Pull Request Guidelines

Existing history uses short action-oriented subjects such as `add initial implementation`; no
Conventional Commit prefix is required. Commit each completed step separately with a short,
descriptive title, and keep each commit cohesive. Pull requests should explain the user-visible
outcome and technical approach, list verification performed, link relevant issues, and include
screenshots for visual changes. Call out schema, migration, backup, or data-loss risks explicitly.

## Data Safety & Product Constraints

Manuscripts remain local and authoritative. Never add telemetry, cloud transmission, or generated
prose without an explicit product decision. Do not commit local databases, backups, build products,
or signing credentials.

## Agent skills

### Issue tracker

Track issues and specs in GitHub Issues for `timothymalcham/gingerwrite-desktop`.
See `docs/agents/issue-tracker.md`.

### Triage labels

Use `needs-triage`, `needs-info`, `ready-for-agent`, `ready-for-human`, and `wontfix`.
See `docs/agents/triage-labels.md`.

### Domain docs

Use the single-context glossary in `CONTEXT.md` and ADRs in `docs/decisions/`.
Read `docs/agents/domain.md` before exploring an affected domain.

### Workflow

See `docs/agents/workflow.md` for skill selection, installation provenance, and the Swift/XCTest
feedback loop. Use the existing repository standards and product constraints when applying skills.
