import AppKit
import SwiftUI

enum EditorialTheme {
    static let canvas = adaptive(dark: 0x161513, light: 0xFAF8F4)
    static let sidebar = adaptive(dark: 0x121110, light: 0xF3EFE8)
    static let inset = adaptive(dark: 0x1D1B18, light: 0xEAE4DA)
    static let selection = adaptive(dark: 0x23201C, light: 0xE7E0D5)
    static let hover = adaptive(dark: 0x1B1916, light: 0xEDE7DD)
    static let divider = adaptive(
        dark: NSColor(srgbRed: 1.0, green: 0.97, blue: 0.93, alpha: 0.075),
        light: NSColor(srgbRed: 0.15, green: 0.13, blue: 0.11, alpha: 0.085))
    static let primaryText = adaptive(dark: 0xEAE4DA, light: 0x24201C)
    static let secondaryText = adaptive(dark: 0x989084, light: 0x6E665C)
    static let quietText = adaptive(dark: 0x655F57, light: 0x9A9186)
    static let accent = adaptive(dark: 0xD4845A, light: 0xB55A32)
    static let accentSubtle = adaptive(
        dark: NSColor(srgbRed: 0.831, green: 0.518, blue: 0.353, alpha: 0.14),
        light: NSColor(srgbRed: 0.710, green: 0.353, blue: 0.196, alpha: 0.11))
    static let accentBorder = adaptive(
        dark: NSColor(srgbRed: 0.831, green: 0.518, blue: 0.353, alpha: 0.30),
        light: NSColor(srgbRed: 0.710, green: 0.353, blue: 0.196, alpha: 0.24))
    static let success = adaptive(dark: 0x85A672, light: 0x4B7340)
    static let warning = adaptive(dark: 0xD9A760, light: 0x9F6F24)
    static let error = adaptive(dark: 0xD66D67, light: 0xB04440)

    static let canvasNSColor = adaptiveNSColor(dark: 0x161513, light: 0xFAF8F4)
    static let primaryTextNSColor = adaptiveNSColor(dark: 0xEAE4DA, light: 0x24201C)
    static let secondaryTextNSColor = adaptiveNSColor(dark: 0x989084, light: 0x6E665C)
    static let accentNSColor = adaptiveNSColor(dark: 0xD4845A, light: 0xB55A32)
    static let textSelectionNSColor = adaptiveNSColor(
        dark: NSColor(srgbRed: 0.831, green: 0.518, blue: 0.353, alpha: 0.26),
        light: NSColor(srgbRed: 0.710, green: 0.353, blue: 0.196, alpha: 0.18))

    private static func adaptive(dark: Int, light: Int) -> Color {
        Color(nsColor: adaptiveNSColor(dark: dark, light: light))
    }

    private static func adaptive(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: adaptiveNSColor(dark: dark, light: light))
    }

    private static func adaptiveNSColor(dark: Int, light: Int) -> NSColor {
        adaptiveNSColor(dark: NSColor(rgb: dark), light: NSColor(rgb: light))
    }

    private static func adaptiveNSColor(dark: NSColor, light: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark ? dark : light
        }
    }
}

enum EditorialFont {
    static func regular(_ size: CGFloat) -> Font {
        .custom("Spectral-Regular", size: size)
    }

    static func medium(_ size: CGFloat) -> Font {
        .custom("Spectral-Medium", size: size)
    }

    static func italic(_ size: CGFloat) -> Font {
        .custom("Spectral-Italic", size: size)
    }
}

extension NSColor {
    fileprivate convenience init(rgb: Int) {
        self.init(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1)
    }
}

struct MainView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var model: AppModel
    @ObservedObject var editor: SaveCoordinator
    @AppStorage("writingSize") private var writingSize = EditorTypography.defaultPointSize
    @AppStorage("spelling") private var spelling = true
    @AppStorage("correction") private var correction = false
    @AppStorage("outlineSidebarWidth") private var outlineSidebarWidth = 250.0
    @AppStorage("inspectorSidebarWidth") private var inspectorSidebarWidth = 280.0
    @State private var expandedNovels: Set<String> = []
    @State private var expandedActs: Set<String> = []
    @State private var rename: RenameRequest?
    @State private var deletion: DeleteRequest?
    @State private var novelSettings: Novel?
    @State private var inspectorTab = InspectorTab.goal
    @State private var outlineVisible = true
    @State private var inspectorVisible = true
    @State private var focusBarVisible = false
    @State private var focusBarTopInset: CGFloat = 0

    struct RenameRequest: Identifiable {
        let id: String
        let entity: LibraryStore.Entity
        let title: String
    }

    struct DeleteRequest: Identifiable {
        let id: String
        let entity: LibraryStore.Entity
        let title: String
    }

    enum InspectorTab: String, CaseIterable, Identifiable {
        case goal = "Goal"
        case spelling = "Spelling"
        case info = "Info"
        var id: Self { self }
    }

    var body: some View {
        HStack(spacing: 0) {
            if outlineVisible && !model.focusMode {
                librarySidebar.frame(width: outlineSidebarWidth)
                SidebarResizeHandle(
                    width: $outlineSidebarWidth,
                    range: 210...400,
                    dragDirection: 1,
                    label: "Resize novels sidebar")
            }
            editorColumn
                .frame(minWidth: 400)
            if inspectorVisible && !model.focusMode {
                SidebarResizeHandle(
                    width: $inspectorSidebarWidth,
                    range: 240...400,
                    dragDirection: -1,
                    label: "Resize inspector")
                inspector.frame(width: inspectorSidebarWidth)
            }
        }
        .onChange(of: editor.sessionID, initial: true) { _, _ in
            if let novelID = model.novelID { expandedNovels.insert(novelID) }
            if let actID = editor.chapter?.summary.actID { expandedActs.insert(actID) }
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(WindowCloseGuard(model: model, focusMode: model.focusMode))
        .background(EditorialTheme.canvas)
        .foregroundStyle(EditorialTheme.primaryText)
        .font(.system(size: 13))
        .tint(EditorialTheme.accent)
        .frame(minWidth: 960, minHeight: 560)
        .overlay(alignment: .top) { focusBar }
        .onChange(of: model.focusMode) { _, focusMode in
            focusBarVisible = false
            if !focusMode { focusBarTopInset = 0 }
        }
        .sheet(item: $rename) { request in
            RenameSheet(title: request.title) { title in
                model.run {
                    try await model.store.rename(request.entity, id: request.id, title: title)
                    return .current
                }
            }
        }
        .sheet(isPresented: $model.newNovelPresented) {
            NewNovelSheet { title, document in
                model.newNovel(title: title, document: document)
            }
        }
        .sheet(item: $novelSettings) { novel in
            NovelSettingsSheet(novel: novel, goal: model.library.goals[novel.id]) { title, goal, zone in
                model.run {
                    try await model.store.rename(.novels, id: novel.id, title: title)
                    try await model.store.setGoal(novelID: novel.id, goal: goal, timeZone: zone)
                    return .novel(novel.id)
                }
            }
        }
        .alert(
            "Delete \(deletion?.title ?? "item")?",
            isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } })
        ) {
            Button("Cancel", role: .cancel) { deletion = nil }
            Button("Delete", role: .destructive) {
                if let deletion { model.delete(deletion.entity, id: deletion.id) }
                deletion = nil
            }
        } message: {
            Text(
                "This permanently removes the item and its chapters from the live library. Retained backups may still contain this writing."
            )
        }
        .alert(
            "Gingerwrite needs attention",
            isPresented: Binding(
                get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var hairline: some View {
        Rectangle().fill(EditorialTheme.divider)
    }

    @ViewBuilder
    private var focusBar: some View {
        if model.focusMode {
            ZStack {
                FocusHoverSensor(
                    visible: focusBarVisible,
                    reveal: { setFocusBarVisible(true) },
                    topInsetChanged: { focusBarTopInset = $0 }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if let chapter = editor.chapter {
                    Text(chapter.summary.title)
                        .font(EditorialFont.regular(13.5))
                        .foregroundStyle(EditorialTheme.secondaryText)
                        .lineLimit(1)
                        .padding(.horizontal, 72)
                        .opacity(focusBarVisible ? 1 : 0)
                }
                HStack {
                    Spacer()
                    Button {
                        model.focusMode = false
                    } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 12))
                            .foregroundStyle(EditorialTheme.secondaryText)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Leave focus mode")
                    .accessibilityLabel("Leave focus mode")
                    .disabled(!focusBarVisible)
                }
                .padding(.horizontal, 10)
                .opacity(focusBarVisible ? 1 : 0)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background(EditorialTheme.sidebar.opacity(focusBarVisible ? 0.96 : 0))
            .overlay(alignment: .bottom) {
                hairline.frame(height: 1)
                    .opacity(focusBarVisible ? 1 : 0)
            }
            .accessibilityHidden(!focusBarVisible)
            .offset(y: -focusBarTopInset)
        }
    }

    private func setFocusBarVisible(_ visible: Bool) {
        guard focusBarVisible != visible else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
            focusBarVisible = visible
        }
    }

    private var librarySidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Spacer()
                QuietIconButton(systemName: "plus", help: "New novel", disabled: !model.canEdit) {
                    model.presentNewNovel()
                }
                QuietIconButton(systemName: "sidebar.left", help: "Hide novels") {
                    outlineVisible = false
                }
            }
            .padding(.leading, 76)
            .padding(.trailing, 10)
            .frame(height: 38)

            Text("LIBRARY")
                .font(.system(size: 10, weight: .medium))
                .tracking(1.3)
                .foregroundStyle(EditorialTheme.quietText)
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 8)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if model.library.novels.isEmpty {
                        Text("Create your first novel to begin.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(EditorialTheme.quietText)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                    }
                    ForEach(model.library.novels) { novel in
                        novelOutline(novel)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 16)
            }

            hairline.frame(maxWidth: .infinity).frame(height: 1)
            HStack(spacing: 8) {
                Menu {
                    Button("Back Up…") { model.backup() }
                    Button("Restore…") { model.restore() }
                    Button("Show Local Library") {
                        NSWorkspace.shared.activateFileViewerSelecting([model.store.url])
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "externaldrive")
                            .font(.system(size: 10.5))
                        Text("Library")
                            .font(.system(size: 11.5))
                    }
                    .foregroundStyle(EditorialTheme.quietText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Library Safety")

                Spacer(minLength: 0)

                HStack(spacing: 5) {
                    if editor.status != "Saved" {
                        Circle()
                            .fill(editor.errorMessage != nil ? EditorialTheme.error : EditorialTheme.warning)
                            .frame(width: 5, height: 5)
                    }
                    Text(editor.status)
                        .font(.system(size: 11))
                        .foregroundStyle(EditorialTheme.quietText)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Save status: \(editor.status)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(EditorialTheme.sidebar.ignoresSafeArea(edges: .top))
    }

    @ViewBuilder
    private func novelOutline(_ novel: Novel) -> some View {
        NovelRow(
            novel: novel,
            expanded: expandedNovels.contains(novel.id),
            selected: model.novelID == novel.id,
            toggle: {
                toggle(novel.id, in: &expandedNovels)
                model.selectNovel(novel.id)
            },
            edit: {
                model.selectNovel(novel.id)
                novelSettings = novel
            }
        )
        .contextMenu {
            Button("Edit Novel…") {
                model.selectNovel(novel.id)
                novelSettings = novel
            }
            Button("Export Text…") { model.exportNovel(id: novel.id, title: novel.title) }
            Divider()
            Button("Delete Novel…", role: .destructive) {
                deletion = .init(id: novel.id, entity: .novels, title: novel.title)
            }
        }

        if expandedNovels.contains(novel.id) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(acts(for: novel)) { act in
                    actOutline(act, novel: novel)
                }
            }
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private func actOutline(_ act: Act, novel: Novel) -> some View {
        let actChapters = chapters(for: act)
        ActRow(
            title: act.title,
            expanded: expandedActs.contains(act.id),
            toggle: { toggle(act.id, in: &expandedActs) },
            addChapter: {
                expandedActs.insert(act.id)
                model.addChapter(act)
            }
        )
        .contextMenu {
            Button("Add Chapter") {
                expandedActs.insert(act.id)
                model.addChapter(act)
            }
            Button("Rename…") {
                rename = .init(id: act.id, entity: .acts, title: act.title)
            }
            Button("Move Up") {
                model.reorder(.acts, id: act.id, parentID: novel.id, direction: -1)
            }
            .disabled(acts(for: novel).first?.id == act.id)
            Button("Move Down") {
                model.reorder(.acts, id: act.id, parentID: novel.id, direction: 1)
            }
            .disabled(acts(for: novel).last?.id == act.id)
        }

        if expandedActs.contains(act.id) {
            ForEach(actChapters) { chapter in
                let count = chapter.id == editor.chapter?.id ? editor.liveCount : chapter.wordCount
                ChapterRow(
                    title: chapter.title,
                    wordCount: count,
                    selected: chapter.id == editor.chapter?.id,
                    action: { model.selectChapter(chapter) }
                )
                .contextMenu {
                    Button("Rename…") {
                        rename = .init(id: chapter.id, entity: .chapters, title: chapter.title)
                    }
                    Button("Move Up") {
                        model.reorder(.chapters, id: chapter.id, parentID: act.id, direction: -1)
                    }
                    .disabled(actChapters.first?.id == chapter.id)
                    Button("Move Down") {
                        model.reorder(.chapters, id: chapter.id, parentID: act.id, direction: 1)
                    }
                    .disabled(actChapters.last?.id == chapter.id)
                    Menu("Move to Act") {
                        ForEach(acts(for: novel).filter { $0.id != act.id }) { target in
                            Button(target.title) {
                                model.run {
                                    try await model.store.moveChapter(id: chapter.id, to: target.id)
                                    return .chapter(chapter.id)
                                }
                            }
                        }
                    }
                    Divider()
                    Button("Delete Chapter…", role: .destructive) {
                        deletion = .init(id: chapter.id, entity: .chapters, title: chapter.title)
                    }
                }
            }
            if actChapters.isEmpty {
                Button {
                    model.addChapter(act)
                } label: {
                    Text("New chapter")
                        .font(.system(size: 12))
                        .foregroundStyle(EditorialTheme.quietText)
                        .padding(.leading, 26)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var editorColumn: some View {
        VStack(spacing: 0) {
            if let chapter = editor.chapter {
                let sessionID = editor.sessionID
                NativeEditor(
                    chapterID: chapter.id, chapterTitle: chapter.summary.title,
                    actTitle: model.library.openingActTitle(for: chapter.summary), initialBody: editor.body,
                    size: writingSize,
                    spelling: spelling, correction: correction, isEditable: model.canEdit,
                    focusMode: model.focusMode, exitFocusMode: { model.focusMode = false },
                    focusActivity: { if model.focusMode { setFocusBarVisible(false) } },
                    changed: { editor.edit($0, composing: $1) }, compositionChanged: editor.setComposition,
                    initialSelection: model.initialSelection,
                    selectionChanged: { model.rememberSelection($0, sessionID: sessionID) }
                )
                .id(editor.sessionID)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(EditorialTheme.canvas)
            } else {
                VStack(spacing: 12) {
                    Text(model.novel == nil ? "A quiet place for your novel" : "Ready for a new chapter")
                        .font(EditorialFont.medium(22))
                        .foregroundStyle(EditorialTheme.primaryText)
                    Text("Your writing stays local on this Mac.")
                        .font(.system(size: 13))
                        .foregroundStyle(EditorialTheme.secondaryText)
                    if model.novel == nil {
                        EditorialButton("Create a novel", style: .accent) {
                            model.presentNewNovel()
                        }
                        .padding(.top, 8)
                    } else if let act = model.acts.first {
                        EditorialButton("Add chapter", style: .accent) {
                            model.addChapter(act)
                        }
                        .padding(.top, 8)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if !model.ready {
                HStack {
                    Text("Reload the library to resume editing.")
                        .foregroundStyle(EditorialTheme.secondaryText)
                    Spacer()
                    EditorialButton("Reload Library", style: .secondary) {
                        Task { await model.reloadLibrary() }
                    }
                    .disabled(model.busy)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(EditorialTheme.inset)
                .overlay(alignment: .top) { hairline.frame(height: 1) }
            }
            if editor.errorMessage != nil {
                HStack(spacing: 10) {
                    Label(editor.status, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(EditorialTheme.error)
                    Spacer()
                    EditorialButton("Retry Save", style: .secondary) {
                        Task { _ = await editor.flush() }
                    }
                    EditorialButton("Export Buffer…", style: .secondary) {
                        model.exportBuffer()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(EditorialTheme.inset)
                .overlay(alignment: .top) { hairline.frame(height: 1) }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .background(EditorialTheme.canvas)
        .overlay(alignment: .top) {
            if !model.focusMode {
                HStack(spacing: 4) {
                    if !outlineVisible {
                        QuietIconButton(systemName: "sidebar.left", help: "Show novels") {
                            outlineVisible = true
                        }
                        .padding(.leading, 76)
                    }
                    Spacer()
                    QuietIconButton(
                        systemName: "arrow.up.left.and.arrow.down.right", help: "Focus mode"
                    ) {
                        model.focusMode = true
                    }
                    QuietIconButton(
                        systemName: "sidebar.right",
                        help: inspectorVisible ? "Hide inspector" : "Show inspector"
                    ) {
                        inspectorVisible.toggle()
                    }
                }
                .padding(.trailing, 10)
                .frame(height: 38)
            }
        }
    }

    private var inspector: some View {
        VStack(spacing: 0) {
            InspectorTabBar(selection: $inspectorTab)

            ScrollView {
                Group {
                    switch inspectorTab {
                    case .goal: goalInspector
                    case .spelling: spellingInspector
                    case .info: infoInspector
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 20)
            }
        }
        .background(EditorialTheme.sidebar)
    }

    @ViewBuilder
    private var goalInspector: some View {
        if let novel = model.novel, let goal = model.library.goals[novel.id],
            let status = GoalCalculator.calculate(
                goal: goal, words: model.total, now: model.now,
                calendar: GoalCalculator.calendar(timeZone: novel.timeZone))
        {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(model.total.formatted())
                                .font(EditorialFont.regular(28))
                                .monospacedDigit()
                                .foregroundStyle(EditorialTheme.primaryText)
                            Text("/ \(goal.target.formatted())")
                                .font(.system(size: 12.5))
                                .monospacedDigit()
                                .foregroundStyle(EditorialTheme.quietText)
                        }
                        Text(goalSummary(status))
                            .font(.system(size: 12.5))
                            .foregroundStyle(EditorialTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(EditorialTheme.inset)
                            Capsule().fill(EditorialTheme.accent).frame(
                                width: max(0, geometry.size.width * goalProgress(target: goal.target)))
                        }
                    }
                    .frame(height: 3)

                    if let daily = GoalCalculator.dailyProgress(
                        goal: goal, words: model.total, todayNetChange: todayNetWordChange,
                        now: model.now, calendar: GoalCalculator.calendar(timeZone: novel.timeZone))
                    {
                        hairline.frame(height: 1)
                            .padding(.vertical, 6)

                        VStack(alignment: .leading, spacing: 10) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("TODAY")
                                    .font(.system(size: 10, weight: .medium))
                                    .tracking(1.3)
                                    .foregroundStyle(EditorialTheme.quietText)
                                Spacer()
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    Text(daily.written.formatted())
                                        .font(.system(size: 12.5, weight: .medium))
                                        .monospacedDigit()
                                        .foregroundStyle(
                                            daily.isComplete
                                                ? EditorialTheme.success : EditorialTheme.primaryText)
                                    Text("/ \(daily.target.formatted())")
                                        .font(.system(size: 12))
                                        .monospacedDigit()
                                        .foregroundStyle(EditorialTheme.quietText)
                                }
                            }

                            GeometryReader { geometry in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(EditorialTheme.inset)
                                    Capsule()
                                        .fill(
                                            daily.isComplete
                                                ? EditorialTheme.success : EditorialTheme.accent
                                        )
                                        .frame(width: max(0, geometry.size.width * daily.fraction))
                                }
                            }
                            .frame(height: 3)

                            Text(dailyProgressMessage(daily))
                                .font(.system(size: 12.5))
                                .foregroundStyle(EditorialTheme.secondaryText)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                StatRows(rows: goalRows(goal: goal, status: status))

                EditorialButton("Edit goal…", style: .secondary) {
                    novelSettings = novel
                }
            }
        } else if let novel = model.novel {
            VStack(alignment: .leading, spacing: 16) {
                InspectorHeading(
                    title: "Writing goal",
                    subtitle:
                        "Choose a total word count and finish date. Your daily pace adapts as you write.")
                EditorialButton("Set goal…", style: .accent) {
                    novelSettings = novel
                }
            }
        } else {
            InspectorEmpty(message: "Select a novel to see its writing goal.")
        }
    }

    @ViewBuilder
    private var spellingInspector: some View {
        if editor.chapter == nil {
            InspectorEmpty(message: "Select a chapter to review spelling.")
        } else if !spelling {
            VStack(alignment: .leading, spacing: 14) {
                InspectorHeading(
                    title: "Spelling is off",
                    subtitle: "Enable spelling checks in Settings to review the current chapter.")
                SettingsLink {
                    Text("Open Settings…")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(EditorialTheme.accent)
                }
                .buttonStyle(.plain)
            }
        } else {
            let misspellings = ChapterAnalysis.misspellings(in: editor.body, language: model.novel?.language)
            VStack(alignment: .leading, spacing: 16) {
                InspectorHeading(
                    title: misspellings.isEmpty
                        ? "No spelling issues"
                        : "\(misspellings.count) \(misspellings.count == 1 ? "flagged word" : "flagged words")",
                    subtitle: misspellings.isEmpty
                        ? "No words flagged by macOS spelling in this chapter."
                        : "Flagged in the current chapter. Repeated words are grouped.")
                if !misspellings.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(misspellings.enumerated()), id: \.element.id) { index, item in
                            HStack(alignment: .firstTextBaseline) {
                                Text(item.word)
                                    .font(EditorialFont.regular(14))
                                    .foregroundStyle(EditorialTheme.primaryText)
                                Spacer()
                                if item.count > 1 {
                                    Text("×\(item.count)")
                                        .font(.system(size: 11.5))
                                        .monospacedDigit()
                                        .foregroundStyle(EditorialTheme.quietText)
                                }
                            }
                            .padding(.vertical, 8)
                            if index < misspellings.count - 1 {
                                hairline.frame(height: 1)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var infoInspector: some View {
        if editor.chapter == nil {
            InspectorEmpty(message: "Select a chapter to see its statistics.")
        } else {
            let stats = ChapterAnalysis.statistics(for: editor.body, words: editor.liveCount)
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(editor.liveCount.formatted())
                            .font(EditorialFont.regular(28))
                            .monospacedDigit()
                            .foregroundStyle(EditorialTheme.primaryText)
                        Text(editor.liveCount == 1 ? "word" : "words")
                            .font(.system(size: 12.5))
                            .foregroundStyle(EditorialTheme.quietText)
                    }
                    Text(chapterComparison)
                        .font(.system(size: 12.5))
                        .foregroundStyle(EditorialTheme.secondaryText)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }

                StatRows(rows: chapterStatRows(stats: stats))
            }
        }
    }

    private func chapterStatRows(stats: ChapterStatistics) -> [(String, String)] {
        var rows = [
            ("Characters", stats.characters.formatted()),
            ("Paragraphs", stats.paragraphs.formatted()),
            ("Sentences", stats.sentences.formatted()),
            ("Reading time", stats.readingTime),
        ]
        if let average = averageChapterWords {
            rows.append(("Book average", "\(average.formatted()) words"))
        }
        return rows
    }

    private func acts(for novel: Novel) -> [Act] {
        model.library.acts.filter { $0.novelID == novel.id }.sorted { $0.position < $1.position }
    }

    private func chapters(for act: Act) -> [ChapterSummary] {
        model.library.chapters.filter { $0.actID == act.id }.sorted { $0.position < $1.position }
    }

    private func toggle(_ id: String, in set: inout Set<String>) {
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
    }

    private func goalProgress(target: Int) -> CGFloat {
        guard target > 0 else { return 0 }
        return min(1, CGFloat(model.total) / CGFloat(target))
    }

    private func goalSummary(_ status: GoalStatus) -> String {
        switch status.state {
        case .complete: return "You reached your finish line."
        case .overdue: return "The deadline has passed. Choose a new date to continue."
        case .active: return "\(status.remaining.formatted()) words left across \(status.days) days."
        }
    }

    private var todayNetWordChange: Int {
        model.library.progress[model.novelID ?? "", default: 0]
            + (editor.liveCount - (editor.chapter?.wordCount ?? 0))
    }

    private func dailyProgressMessage(_ daily: DailyGoalProgress) -> String {
        if daily.isComplete {
            let ahead = daily.written - daily.target
            if ahead > 0 {
                return "Daily goal reached — \(ahead.formatted()) ahead."
            }
            return "Daily goal reached."
        }
        let left = daily.remaining
        return "\(left.formatted()) \(left == 1 ? "word" : "words") left for today’s goal."
    }

    private func goalRows(goal: WritingGoal, status: GoalStatus) -> [(String, String)] {
        let delta = todayNetWordChange
        return [
            ("Remaining", status.remaining.formatted()),
            ("Daily pace", status.pace.map { "\($0.formatted()) words" } ?? "Deadline passed"),
            ("Today", "\(delta > 0 ? "+" : "")\(delta.formatted()) words"),
            ("Deadline", goal.deadline),
        ]
    }

    private var selectedNovelChapterCounts: [Int] {
        let actIDs = Set(model.acts.map(\.id))
        return model.library.chapters.filter { actIDs.contains($0.actID) }.map { chapter in
            chapter.id == editor.chapter?.id ? editor.liveCount : chapter.wordCount
        }
    }

    private var averageChapterWords: Int? {
        let counts = selectedNovelChapterCounts
        guard counts.count > 1 else { return nil }
        return counts.reduce(0, +) / counts.count
    }

    private var chapterComparison: String {
        guard let average = averageChapterWords, average > 0 else {
            return "Add more chapters to compare this one with the rest of your book."
        }
        let difference = Double(editor.liveCount - average) / Double(average)
        let percentage = Int((abs(difference) * 100).rounded())
        if percentage < 5 { return "About the same length as your average chapter." }
        return "\(percentage)% \(difference > 0 ? "longer" : "shorter") than your average chapter."
    }
}

private struct InspectorTabBar: View {
    @Binding var selection: MainView.InspectorTab
    @State private var hovered: MainView.InspectorTab?
    @FocusState private var focusedTab: MainView.InspectorTab?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(MainView.InspectorTab.allCases) { tab in
                let isSelected = selection == tab
                let isFocused = focusedTab == tab
                Button {
                    selection = tab
                } label: {
                    Text(tab.rawValue)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(
                            isSelected
                                ? EditorialTheme.primaryText
                                : hovered == tab ? EditorialTheme.secondaryText : EditorialTheme.quietText
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(isFocused ? EditorialTheme.hover : .clear)
                        .contentShape(Rectangle())
                        .overlay(alignment: .bottom) {
                            Rectangle()
                                .fill(isSelected ? EditorialTheme.accent : .clear)
                                .frame(height: 1.5)
                        }
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .focused($focusedTab, equals: tab)
                .onHover { hovering in
                    hovered = hovering ? tab : (hovered == tab ? nil : hovered)
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(EditorialTheme.divider).frame(height: 1)
        }
    }
}

private struct EditorialButton: View {
    enum Style {
        case accent
        case secondary
    }

    let title: String
    let style: Style
    let action: () -> Void
    @State private var hovering = false
    @FocusState private var isFocused: Bool

    init(_ title: String, style: Style, action: @escaping () -> Void) {
        self.title = title
        self.style = style
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(style == .accent ? EditorialTheme.accent : EditorialTheme.primaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(backgroundColor)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(isFocused ? EditorialTheme.accent : borderColor, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .focused($isFocused)
        .onHover { hovering = $0 }
    }

    private var backgroundColor: Color {
        switch style {
        case .accent:
            return hovering ? EditorialTheme.accent.opacity(0.20) : EditorialTheme.accentSubtle
        case .secondary:
            return hovering ? EditorialTheme.selection : EditorialTheme.inset
        }
    }

    private var borderColor: Color {
        switch style {
        case .accent: return EditorialTheme.accentBorder
        case .secondary: return EditorialTheme.divider
        }
    }
}

private struct QuietIconButton: View {
    let systemName: String
    let help: String
    var disabled = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(hovering ? EditorialTheme.primaryText : EditorialTheme.quietText)
                .frame(width: 24, height: 24)
                .background(hovering ? EditorialTheme.hover : .clear)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct SidebarResizeHandle: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    let dragDirection: Double
    let label: String
    @State private var dragOrigin: Double?

    var body: some View {
        Rectangle()
            .fill(EditorialTheme.divider)
            .frame(width: 1)
            .ignoresSafeArea(edges: .top)
            .overlay {
                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { value in
                                if dragOrigin == nil { dragOrigin = width }
                                setWidth(
                                    (dragOrigin ?? width)
                                        + Double(value.translation.width) * dragDirection)
                            }
                            .onEnded { _ in dragOrigin = nil }
                    )
                    .onHover { hovering in
                        (hovering ? NSCursor.resizeLeftRight : NSCursor.arrow).set()
                    }
            }
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue("\(Int(width.rounded())) points")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: setWidth(width + 20)
                case .decrement: setWidth(width - 20)
                @unknown default: break
                }
            }
            .help("Drag to resize")
    }

    private func setWidth(_ newWidth: Double) {
        width = min(max(newWidth, range.lowerBound), range.upperBound)
    }
}

private struct FocusHoverSensor: NSViewRepresentable {
    let visible: Bool
    let reveal: () -> Void
    let topInsetChanged: (CGFloat) -> Void

    func makeNSView(context: Context) -> HoverView {
        let view = HoverView()
        view.reveal = reveal
        view.topInsetChanged = topInsetChanged
        view.setBarVisible(visible)
        return view
    }

    func updateNSView(_ view: HoverView, context: Context) {
        view.reveal = reveal
        view.topInsetChanged = topInsetChanged
        view.setBarVisible(visible)
    }

    final class HoverView: NSView {
        var reveal: (() -> Void)?
        var topInsetChanged: ((CGFloat) -> Void)?
        private var hoverArea: NSTrackingArea?
        private var barVisible = false
        private let windowButtons: [NSButton]

        override init(frame frameRect: NSRect) {
            let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
            let close = NSWindow.standardWindowButton(.closeButton, for: style)!
            let minimize = NSWindow.standardWindowButton(.miniaturizeButton, for: style)!
            let zoom = NSWindow.standardWindowButton(.zoomButton, for: style)!
            windowButtons = [close, minimize, zoom]
            super.init(frame: frameRect)
            close.target = self
            close.action = #selector(closeWindow)
            minimize.target = self
            minimize.action = #selector(minimizeWindow)
            zoom.target = self
            zoom.action = #selector(zoomWindow)
            for button in windowButtons {
                button.isHidden = true
                addSubview(button)
            }
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.reportTopInset() }
        }

        override func layout() {
            super.layout()
            var x: CGFloat = 12
            for button in windowButtons {
                button.frame.origin = NSPoint(x: x, y: (bounds.height - button.frame.height) / 2)
                x += button.frame.width + 8
            }
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let hoverArea { removeTrackingArea(hoverArea) }
            let area = NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self)
            addTrackingArea(area)
            hoverArea = area
        }

        override func mouseEntered(with event: NSEvent) { reveal?() }
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard barVisible, let hit = super.hitTest(point), hit !== self else { return nil }
            return hit
        }

        func setBarVisible(_ visible: Bool) {
            guard barVisible != visible else { return }
            barVisible = visible
            for button in windowButtons { button.isHidden = !visible }
        }

        private func reportTopInset() {
            guard let contentView = window?.contentView else { return }
            let frameInContent = convert(bounds, to: contentView)
            let inset =
                if contentView.isFlipped {
                    frameInContent.minY - contentView.bounds.minY
                } else {
                    contentView.bounds.maxY - frameInContent.maxY
                }
            topInsetChanged?(max(0, inset))
        }

        @objc private func closeWindow() { window?.performClose(nil) }
        @objc private func minimizeWindow() { window?.performMiniaturize(nil) }
        @objc private func zoomWindow() { window?.performZoom(nil) }
    }
}

private struct NovelRow: View {
    let novel: Novel
    let expanded: Bool
    let selected: Bool
    let toggle: () -> Void
    let edit: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: toggle) {
                HStack(spacing: 7) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .frame(width: 10)
                        .foregroundStyle(EditorialTheme.quietText)
                    Text(novel.title)
                        .font(EditorialFont.medium(15))
                        .foregroundStyle(selected ? EditorialTheme.primaryText : EditorialTheme.secondaryText)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: edit) {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(EditorialTheme.quietText)
            .opacity(hovering ? 1 : 0)
            .help("Edit \(novel.title)")
            .accessibilityLabel("Edit \(novel.title)")
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .frame(height: 32)
        .background(hovering ? EditorialTheme.hover : .clear)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .onHover { hovering = $0 }
    }
}

private struct ActRow: View {
    let title: String
    let expanded: Bool
    let toggle: () -> Void
    let addChapter: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: toggle) {
                HStack(spacing: 6) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .frame(width: 10)
                        .foregroundStyle(EditorialTheme.quietText)
                    Text(title)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(EditorialTheme.secondaryText)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: addChapter) {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .medium))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(EditorialTheme.quietText)
            .opacity(hovering ? 1 : 0.35)
            .help("Add chapter to \(title)")
            .accessibilityLabel("Add chapter to \(title)")
        }
        .padding(.leading, 18)
        .padding(.trailing, 4)
        .frame(height: 28)
        .background(hovering ? EditorialTheme.hover : .clear)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .onHover { hovering = $0 }
    }
}

private struct ChapterRow: View {
    let title: String
    let wordCount: Int
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(
                        selected || hovering ? EditorialTheme.primaryText : EditorialTheme.secondaryText
                    )
                    .lineLimit(1)
                Spacer(minLength: 6)
                if wordCount > 0 {
                    Text(wordCount.formatted())
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(EditorialTheme.quietText)
                }
            }
            .padding(.leading, 34)
            .padding(.trailing, 10)
            .frame(height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(selected ? EditorialTheme.selection : hovering ? EditorialTheme.hover : .clear)
        .overlay(alignment: .leading) {
            if selected {
                RoundedRectangle(cornerRadius: 1)
                    .fill(EditorialTheme.accent)
                    .frame(width: 2, height: 14)
                    .padding(.leading, 22)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct InspectorHeading: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(EditorialFont.medium(17))
                .foregroundStyle(EditorialTheme.primaryText)
            Text(subtitle)
                .font(.system(size: 12.5))
                .foregroundStyle(EditorialTheme.secondaryText)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct InspectorEmpty: View {
    let message: String
    var body: some View {
        Text(message)
            .font(.system(size: 12.5))
            .foregroundStyle(EditorialTheme.quietText)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct StatRows: View {
    let rows: [(String, String)]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack(alignment: .firstTextBaseline) {
                    Text(row.0)
                        .font(.system(size: 12.5))
                        .foregroundStyle(EditorialTheme.secondaryText)
                    Spacer()
                    Text(row.1)
                        .font(.system(size: 12.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(EditorialTheme.primaryText)
                        .multilineTextAlignment(.trailing)
                }
                .padding(.vertical, 10)
                if index < rows.count - 1 {
                    Rectangle().fill(EditorialTheme.divider).frame(height: 1)
                }
            }
        }
    }
}

struct MisspelledWord: Identifiable, Equatable {
    let word: String
    let count: Int
    var id: String { word.lowercased() }
}

struct ChapterStatistics: Equatable {
    let characters: Int
    let paragraphs: Int
    let sentences: Int
    let readingTime: String
}

enum ChapterAnalysis {
    static func misspellings(in text: String, language: String?) -> [MisspelledWord] {
        guard !text.isEmpty else { return [] }
        let checker = NSSpellChecker.shared
        let documentTag = NSSpellChecker.uniqueSpellDocumentTag()
        defer { checker.closeSpellDocument(withTag: documentTag) }
        let length = (text as NSString).length
        var offset = 0
        var order: [String] = []
        var entries: [String: (word: String, count: Int)] = [:]
        while offset < length {
            var wordCount = 0
            let range = checker.checkSpelling(
                of: text, startingAt: offset, language: language, wrap: false,
                inSpellDocumentWithTag: documentTag, wordCount: &wordCount)
            guard range.location != NSNotFound, range.length > 0 else { break }
            let word = (text as NSString).substring(with: range)
            let key = word.lowercased()
            if let existing = entries[key] {
                entries[key] = (existing.word, existing.count + 1)
            } else {
                order.append(key)
                entries[key] = (word, 1)
            }
            offset = NSMaxRange(range)
        }
        return order.compactMap { key in
            entries[key].map { MisspelledWord(word: $0.word, count: $0.count) }
        }
    }

    static func statistics(for text: String, words: Int) -> ChapterStatistics {
        let paragraphs = text.components(separatedBy: .newlines).filter {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }.count
        var sentences = 0
        (text as NSString).enumerateSubstrings(
            in: NSRange(location: 0, length: (text as NSString).length), options: .bySentences
        ) { substring, _, _, _ in
            if substring?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                sentences += 1
            }
        }
        let minutes = words == 0 ? 0 : max(1, Int(ceil(Double(words) / 238)))
        return ChapterStatistics(
            characters: text.count,
            paragraphs: paragraphs,
            sentences: sentences,
            readingTime: minutes == 1 ? "1 min" : "\(minutes) min")
    }
}

struct RenameSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var title: String
    let save: (String) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Rename")
                .font(EditorialFont.medium(20))
                .foregroundStyle(EditorialTheme.primaryText)
            PlainField(label: "Title", text: $title)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    save(title)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .font(.system(size: 13))
        .padding(24)
        .frame(width: 400)
        .tint(EditorialTheme.accent)
    }
}

struct NewNovelSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var document: ImportedDocument?
    @State private var choosingDocument = false
    @State private var importingDocument = false
    @State private var importError: String?
    let create: (String, ImportedDocument?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Create novel")
                    .font(EditorialFont.medium(22))
                    .foregroundStyle(EditorialTheme.primaryText)
                Text("Name your novel and optionally start with an existing document.")
                    .foregroundStyle(EditorialTheme.secondaryText)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Novel title")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(EditorialTheme.secondaryText)
                PlainField(label: "Novel title", text: $title)
                    .frame(height: 28)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Starting document")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(EditorialTheme.secondaryText)
                documentPicker
                Text(
                    "Markdown and Word (.docx) are supported. Gingerwrite imports a copy and leaves the original unchanged."
                )
                .font(.system(size: 12))
                .foregroundStyle(EditorialTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }

            if let importError {
                Label(importError, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(EditorialTheme.error)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create novel") {
                    create(title.trimmingCharacters(in: .whitespacesAndNewlines), document)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(
                    title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || importingDocument)
            }
        }
        .font(.system(size: 13))
        .padding(26)
        .frame(width: 520)
        .tint(EditorialTheme.accent)
        .fileImporter(
            isPresented: $choosingDocument,
            allowedContentTypes: ManuscriptImporter.allowedContentTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first { importDocument(from: url) }
            case .failure(let error):
                importError = error.localizedDescription
            }
        }
    }

    @ViewBuilder
    private var documentPicker: some View {
        if let document {
            HStack(spacing: 12) {
                Image(systemName: document.format == .markdown ? "doc.plaintext" : "doc.richtext")
                    .foregroundStyle(EditorialTheme.secondaryText)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 3) {
                    Text(document.sourceName)
                        .lineLimit(1)
                    Text(document.format.rawValue)
                        .font(.system(size: 12))
                        .foregroundStyle(EditorialTheme.secondaryText)
                }
                Spacer(minLength: 8)
                Button(importingDocument ? "Importing…" : "Replace…") { choosingDocument = true }
                    .buttonStyle(.bordered)
                    .disabled(importingDocument)
                Button {
                    self.document = nil
                    importError = nil
                } label: {
                    Image(systemName: "xmark")
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Remove starting document")
                .accessibilityLabel("Remove starting document")
                .disabled(importingDocument)
            }
            .padding(12)
            .background(EditorialTheme.inset)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            Button {
                choosingDocument = true
            } label: {
                HStack(spacing: 8) {
                    if importingDocument {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "doc.badge.plus")
                    }
                    Text(importingDocument ? "Importing…" : "Choose document…")
                }
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .contentShape(Rectangle())
            }
            .buttonStyle(.bordered)
            .disabled(importingDocument)
        }
    }

    private func importDocument(from url: URL) {
        importingDocument = true
        importError = nil
        Task {
            do {
                let imported = try await Task.detached(priority: .userInitiated) {
                    try ManuscriptImporter.load(from: url)
                }.value
                document = imported
                if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    title = imported.chapterTitle
                }
            } catch {
                importError = "Couldn’t import \(url.lastPathComponent): \(error.localizedDescription)"
            }
            importingDocument = false
        }
    }
}

struct NovelSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let novel: Novel
    let save: (String, WritingGoal?, String) -> Void
    @State private var title: String
    @State private var goalEnabled: Bool
    @State private var targetText: String
    @State private var deadline: Date
    @State private var timeZoneID: String

    init(novel: Novel, goal: WritingGoal?, save: @escaping (String, WritingGoal?, String) -> Void) {
        self.novel = novel
        self.save = save
        _title = State(initialValue: novel.title)
        _goalEnabled = State(initialValue: goal != nil)
        _targetText = State(initialValue: goal.map { String($0.target) } ?? "80000")
        let calendar = GoalCalculator.calendar(timeZone: novel.timeZone)
        _deadline = State(
            initialValue: goal.flatMap { GoalCalculator.date($0.deadline, calendar: calendar) }
                ?? calendar.date(byAdding: .month, value: 3, to: Date())!)
        _timeZoneID = State(initialValue: novel.timeZone)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Novel settings")
                    .font(EditorialFont.medium(22))
                    .foregroundStyle(EditorialTheme.primaryText)
                Text("Update the novel title and its writing goal.")
                    .foregroundStyle(EditorialTheme.secondaryText)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Title")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(EditorialTheme.secondaryText)
                PlainField(label: "Novel title", text: $title)
            }
            Divider()
            Toggle("Track a writing goal", isOn: $goalEnabled)
            if goalEnabled {
                Form {
                    HStack {
                        Text("Total target words")
                        PlainField(label: "Total target words", text: $targetText)
                    }
                    DatePicker("Deadline", selection: $deadline, displayedComponents: .date)
                        .environment(\.timeZone, TimeZone(identifier: timeZoneID) ?? .current)
                    Picker("Calendar time zone", selection: $timeZoneID) {
                        ForEach(TimeZone.knownTimeZoneIdentifiers, id: \.self) { Text($0).tag($0) }
                    }
                    .onChange(of: timeZoneID) { previousTimeZoneID, selectedTimeZoneID in
                        let deadlineKey = GoalCalculator.dateKey(deadline, timeZone: previousTimeZoneID)
                        if let date = GoalCalculator.date(
                            deadlineKey, calendar: GoalCalculator.calendar(timeZone: selectedTimeZoneID))
                        {
                            deadline = date
                        }
                    }
                }
                Text("Existing manuscript words count toward the target. Your required pace updates daily.")
                    .font(.system(size: 12))
                    .foregroundStyle(EditorialTheme.secondaryText)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    let goal =
                        goalEnabled
                        ? WritingGoal(
                            target: Int(targetText)!,
                            deadline: GoalCalculator.dateKey(deadline, timeZone: timeZoneID))
                        : nil
                    save(title, goal, timeZoneID)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(
                    title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || (goalEnabled && (Int(targetText) ?? 0) <= 0))
            }
        }
        .font(.system(size: 13))
        .padding(26)
        .frame(width: 540)
        .tint(EditorialTheme.accent)
    }
}
