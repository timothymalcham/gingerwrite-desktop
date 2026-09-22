import AppKit
import SwiftUI

enum TokyoNight {
    static let chrome = adaptive(dark: 0x20242A, light: 0xF0F1F4)
    static let canvas = adaptive(dark: 0x1A1B26, light: 0xE6E7ED)
    static let sidebar = adaptive(dark: 0x16161E, light: 0xD5D6DB)
    static let inset = adaptive(dark: 0x14141B, light: 0xDCDDE3)
    static let selection = adaptive(dark: 0x202330, light: 0xC4C8DA)
    static let hover = adaptive(dark: 0x1C1D29, light: 0xCED0D9)
    static let divider = adaptive(dark: 0x101014, light: 0xC1C2C7)
    static let primaryText = adaptive(dark: 0xA9B1D6, light: 0x343B58)
    static let secondaryText = adaptive(dark: 0x787C99, light: 0x6C6E75)
    static let quietText = adaptive(dark: 0x515670, light: 0x8C8E96)
    static let accent = adaptive(dark: 0x7AA2F7, light: 0x2959AA)
    static let success = adaptive(dark: 0x9ECE6A, light: 0x385F0D)
    static let warning = adaptive(dark: 0xE0AF68, light: 0x8F5E15)
    static let error = adaptive(dark: 0xF7768E, light: 0x8C4351)

    static let canvasNSColor = adaptiveNSColor(dark: 0x1A1B26, light: 0xE6E7ED)
    static let primaryTextNSColor = adaptiveNSColor(dark: 0xA9B1D6, light: 0x343B58)
    static let selectionNSColor = adaptiveNSColor(dark: 0x515C7E, light: 0xB6BDD5)

    private static func adaptive(dark: Int, light: Int) -> Color {
        Color(nsColor: adaptiveNSColor(dark: dark, light: light))
    }

    private static func adaptiveNSColor(dark: Int, light: Int) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(rgb: isDark ? dark : light)
        }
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
    @AppStorage("outlineSidebarWidth") private var outlineSidebarWidth = 270.0
    @AppStorage("inspectorSidebarWidth") private var inspectorSidebarWidth = 300.0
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
                    range: 220...420,
                    dragDirection: 1,
                    label: "Resize novels sidebar")
            }
            editorColumn
                .frame(minWidth: 400)
            if inspectorVisible && !model.focusMode {
                SidebarResizeHandle(
                    width: $inspectorSidebarWidth,
                    range: 240...420,
                    dragDirection: -1,
                    label: "Resize inspector")
                inspector.frame(width: inspectorSidebarWidth)
            }
        }
        .onChange(of: editor.sessionID, initial: true) { _, _ in
            if let novelID = model.novelID { expandedNovels.insert(novelID) }
            if let actID = editor.chapter?.summary.actID { expandedActs.insert(actID) }
        }
        .background(WindowCloseGuard(model: model))
        .background(TokyoNight.canvas)
        .foregroundStyle(TokyoNight.primaryText)
        .font(.system(size: 13))
        .tint(TokyoNight.accent)
        .frame(minWidth: 960, minHeight: 560)
        .overlay(alignment: .top) { focusBar }
        .toolbar {
            if !model.focusMode {
                ToolbarItem(placement: .navigation) {
                    Button {
                        outlineVisible.toggle()
                    } label: {
                        Label("Toggle novels", systemImage: "sidebar.left")
                    }
                }
                ToolbarItemGroup {
                    Button {
                        inspectorVisible.toggle()
                    } label: {
                        Label("Toggle inspector", systemImage: "sidebar.right")
                    }
                    Button {
                        model.focusMode = true
                    } label: {
                        Label("Focus mode", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                }
            }
        }
        .toolbarBackground(TokyoNight.chrome, for: .windowToolbar)
        .toolbarBackground(.visible, for: .windowToolbar)
        .toolbar(model.focusMode ? .hidden : .visible, for: .windowToolbar)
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

    private var divider: some View {
        Rectangle().fill(TokyoNight.divider).frame(width: 1)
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
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(TokyoNight.secondaryText)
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
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Leave focus mode")
                    .accessibilityLabel("Leave focus mode")
                    .disabled(!focusBarVisible)
                }
                .padding(.horizontal, 7)
                .opacity(focusBarVisible ? 1 : 0)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background(TokyoNight.sidebar.opacity(focusBarVisible ? 1 : 0))
            .overlay(alignment: .bottom) {
                Rectangle().fill(TokyoNight.divider).frame(height: 1)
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
            HStack(spacing: 10) {
                Text("Novels")
                    .font(.system(size: 18, weight: .medium))
                Spacer()
                Button {
                    model.presentNewNovel()
                } label: {
                    Image(systemName: "doc.badge.plus")
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("New novel")
                .accessibilityLabel("New novel")
                .disabled(!model.canEdit)
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
            .padding(.bottom, 12)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if model.library.novels.isEmpty {
                        Text("Create your first novel to begin.")
                            .foregroundStyle(TokyoNight.secondaryText)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                    }
                    ForEach(model.library.novels) { novel in
                        novelOutline(novel)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }

            divider.frame(maxWidth: .infinity).frame(height: 1)
            HStack(spacing: 10) {
                Menu {
                    Button("Back Up…") { model.backup() }
                    Button("Restore…") { model.restore() }
                    Button("Show Local Library") {
                        NSWorkspace.shared.activateFileViewerSelecting([model.store.url])
                    }
                } label: {
                    Label("Library Safety", systemImage: "lock.shield")
                        .padding(.horizontal, 4)
                        .padding(.vertical, 8)
                }
                .menuStyle(.borderlessButton)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Circle()
                        .fill(editor.status == "Saved" ? TokyoNight.success : TokyoNight.warning)
                        .frame(width: 6, height: 6)
                    Text(editor.status)
                        .font(.system(size: 12))
                        .foregroundStyle(TokyoNight.secondaryText)
                        .lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Save status: \(editor.status)")
            }
            .padding(8)
        }
        .background(TokyoNight.sidebar)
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
            ForEach(acts(for: novel)) { act in
                actOutline(act, novel: novel)
            }
        }
    }

    @ViewBuilder
    private func actOutline(_ act: Act, novel: Novel) -> some View {
        OutlineRow(
            title: act.title,
            icon: expandedActs.contains(act.id) ? "chevron.down" : "chevron.right",
            indentation: 22,
            selected: false,
            action: { toggle(act.id, in: &expandedActs) }
        )
        .contextMenu {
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
            ForEach(chapters(for: act)) { chapter in
                OutlineRow(
                    title: chapter.title,
                    icon: "doc.text",
                    indentation: 42,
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
                    .disabled(chapters(for: act).first?.id == chapter.id)
                    Button("Move Down") {
                        model.reorder(.chapters, id: chapter.id, parentID: act.id, direction: 1)
                    }
                    .disabled(chapters(for: act).last?.id == chapter.id)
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
            OutlineRow(
                title: "Add chapter",
                icon: "plus",
                indentation: 42,
                selected: false,
                muted: true,
                action: { model.addChapter(act) }
            )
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
                .frame(
                    maxWidth: EditorTypography.maximumEditorWidth(
                        size: writingSize, focusMode: model.focusMode)
                )
                .frame(maxWidth: .infinity)
                .background(TokyoNight.canvas)
            } else {
                ContentUnavailableView {
                    Label(
                        model.novel == nil ? "A place for your next novel" : "Ready for a new chapter",
                        systemImage: "book.closed")
                } description: {
                    Text("Your writing stays on this Mac.")
                } actions: {
                    if model.novel == nil {
                        Button("Create a novel") { model.presentNewNovel() }
                            .buttonStyle(.borderedProminent)
                    } else if let act = model.acts.first {
                        Button("Add chapter") { model.addChapter(act) }
                    }
                }
                .foregroundStyle(TokyoNight.primaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if !model.ready {
                HStack {
                    Text("Reload the library to resume editing.")
                    Spacer()
                    Button("Reload Library") { Task { await model.reloadLibrary() } }
                        .disabled(model.busy)
                }
                .padding(12)
                .background(TokyoNight.inset)
            }
            if editor.errorMessage != nil {
                HStack {
                    Label(editor.status, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(TokyoNight.error)
                    Spacer()
                    Button("Retry Save") { Task { _ = await editor.flush() } }
                    Button("Export Buffer…") { model.exportBuffer() }
                }
                .padding(12)
                .background(TokyoNight.inset)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity)
        .background(TokyoNight.canvas)
    }

    private var inspector: some View {
        VStack(spacing: 0) {
            VStack(spacing: 14) {
                HStack {
                    Text("Inspector")
                        .font(.system(size: 18, weight: .medium))
                    Spacer()
                }
                Picker("Inspector", selection: $inspectorTab) {
                    ForEach(InspectorTab.allCases) { tab in Text(tab.rawValue).tag(tab) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }
            .padding(16)
            divider.frame(maxWidth: .infinity).frame(height: 1)

            ScrollView {
                Group {
                    switch inspectorTab {
                    case .goal: goalInspector
                    case .spelling: spellingInspector
                    case .info: infoInspector
                    }
                }
                .padding(16)
            }
        }
        .background(TokyoNight.sidebar)
    }

    @ViewBuilder
    private var goalInspector: some View {
        if let novel = model.novel, let goal = model.library.goals[novel.id],
            let status = GoalCalculator.calculate(
                goal: goal, words: model.total, now: model.now,
                calendar: GoalCalculator.calendar(timeZone: novel.timeZone))
        {
            VStack(alignment: .leading, spacing: 22) {
                InspectorHeading(title: "Manuscript goal", subtitle: goalSummary(status))
                VStack(alignment: .leading, spacing: 8) {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(TokyoNight.inset)
                            Capsule().fill(TokyoNight.accent).frame(
                                width: geometry.size.width * goalProgress(target: goal.target))
                        }
                    }
                    .frame(height: 7)
                    HStack {
                        Text("\(model.total.formatted()) written")
                        Spacer()
                        Text("\(goal.target.formatted()) words")
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(TokyoNight.secondaryText)
                    if status.state == .active, let pace = status.pace {
                        Text(dailyPaceMessage(pace))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(TokyoNight.primaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                    }
                }
                StatRows(rows: goalRows(goal: goal, status: status))
                Button("Edit novel & goal…") { novelSettings = novel }
                    .buttonStyle(.bordered)
            }
        } else if let novel = model.novel {
            VStack(alignment: .leading, spacing: 18) {
                InspectorHeading(
                    title: "Set a writing goal",
                    subtitle:
                        "Choose a total word count and deadline. Your daily pace will adapt as you write.")
                Button("Set goal…") { novelSettings = novel }
                    .buttonStyle(.borderedProminent)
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
                SettingsLink { Text("Open Settings…") }
            }
        } else {
            let misspellings = ChapterAnalysis.misspellings(in: editor.body, language: model.novel?.language)
            VStack(alignment: .leading, spacing: 16) {
                InspectorHeading(
                    title: misspellings.isEmpty
                        ? "No spelling issues" : "\(misspellings.count) spelling issues",
                    subtitle: misspellings.isEmpty
                        ? "The current chapter has no words flagged by macOS spelling."
                        : "Words flagged in the current chapter. Repeated words are grouped.")
                ForEach(misspellings) { item in
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.word)
                            .foregroundStyle(TokyoNight.primaryText)
                        Spacer()
                        if item.count > 1 {
                            Text("×\(item.count)")
                                .font(.system(size: 12))
                                .foregroundStyle(TokyoNight.secondaryText)
                        }
                    }
                    .padding(.vertical, 9)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(TokyoNight.divider).frame(height: 1)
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
            VStack(alignment: .leading, spacing: 22) {
                InspectorHeading(title: "Chapter statistics", subtitle: chapterComparison)
                StatRows(rows: [
                    ("Words", editor.liveCount.formatted()),
                    ("Characters", stats.characters.formatted()),
                    ("Paragraphs", stats.paragraphs.formatted()),
                    ("Sentences", stats.sentences.formatted()),
                    ("Reading time", stats.readingTime),
                ])
                if let average = averageChapterWords {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Book average")
                            .font(.system(size: 12))
                            .foregroundStyle(TokyoNight.secondaryText)
                        Text("\(average.formatted()) words per chapter")
                            .font(.system(size: 17, weight: .medium))
                    }
                }
            }
        }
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

    private func dailyPaceMessage(_ pace: Int) -> String {
        "Write \(pace.formatted()) \(pace == 1 ? "word" : "words") a day to reach this goal."
    }

    private func goalRows(goal: WritingGoal, status: GoalStatus) -> [(String, String)] {
        let delta =
            model.library.progress[model.novelID ?? "", default: 0]
            + (editor.liveCount - (editor.chapter?.wordCount ?? 0))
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

private struct SidebarResizeHandle: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    let dragDirection: Double
    let label: String
    @State private var dragOrigin: Double?

    var body: some View {
        Rectangle()
            .fill(TokyoNight.divider)
            .frame(width: 1)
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
                HStack(spacing: 8) {
                    Image(systemName: expanded ? "folder.fill" : "folder")
                        .frame(width: 16)
                        .foregroundStyle(selected ? TokyoNight.accent : TokyoNight.secondaryText)
                    Text(novel.title).lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(TokyoNight.quietText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: edit) {
                Image(systemName: "pencil")
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(TokyoNight.secondaryText)
            .help("Edit \(novel.title)")
            .accessibilityLabel("Edit \(novel.title)")
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .frame(height: 34)
        .background(selected ? TokyoNight.selection : hovering ? TokyoNight.hover : .clear)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .onHover { hovering = $0 }
    }
}

private struct OutlineRow: View {
    let title: String
    let icon: String
    let indentation: CGFloat
    let selected: Bool
    var muted = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: icon.hasPrefix("chevron") ? 10 : 12, weight: .medium))
                    .frame(width: 16)
                    .foregroundStyle(selected ? TokyoNight.accent : TokyoNight.secondaryText)
                Text(title).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, indentation)
            .padding(.trailing, 8)
            .frame(height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(muted ? TokyoNight.secondaryText : TokyoNight.primaryText)
        .background(selected ? TokyoNight.selection : hovering ? TokyoNight.hover : .clear)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct InspectorHeading: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 16, weight: .medium))
            Text(subtitle)
                .foregroundStyle(TokyoNight.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct InspectorEmpty: View {
    let message: String
    var body: some View {
        Text(message)
            .foregroundStyle(TokyoNight.secondaryText)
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
                    Text(row.0).foregroundStyle(TokyoNight.secondaryText)
                    Spacer()
                    Text(row.1)
                        .font(.system(size: 13, weight: .medium))
                        .multilineTextAlignment(.trailing)
                }
                .padding(.vertical, 10)
                if index < rows.count - 1 {
                    Rectangle().fill(TokyoNight.divider).frame(height: 1)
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
            Text("Rename").font(.system(size: 19, weight: .medium))
            PlainField(label: "Title", text: $title)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    save(title)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .font(.system(size: 13))
        .padding(24)
        .frame(width: 400)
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
                    .font(.system(size: 20, weight: .medium))
                Text("Name your novel and optionally start with an existing document.")
                    .foregroundStyle(TokyoNight.secondaryText)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Novel title")
                    .font(.system(size: 12, weight: .medium))
                PlainField(label: "Novel title", text: $title)
                    .frame(height: 28)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Starting document")
                    .font(.system(size: 12, weight: .medium))
                documentPicker
                Text(
                    "Markdown and Word (.docx) are supported. Gingerwrite imports a copy and leaves the original unchanged."
                )
                .font(.system(size: 12))
                .foregroundStyle(TokyoNight.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            }

            if let importError {
                Label(importError, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(TokyoNight.error)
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
        .tint(TokyoNight.accent)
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
                    .foregroundStyle(TokyoNight.secondaryText)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 3) {
                    Text(document.sourceName)
                        .lineLimit(1)
                    Text(document.format.rawValue)
                        .font(.system(size: 12))
                        .foregroundStyle(TokyoNight.secondaryText)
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
            .background(TokyoNight.inset)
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
                .frame(height: 54)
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

    init(
        novel: Novel, goal: WritingGoal?,
        save: @escaping (String, WritingGoal?, String) -> Void
    ) {
        self.novel = novel
        self.save = save
        _title = State(initialValue: novel.title)
        _goalEnabled = State(initialValue: goal != nil)
        _targetText = State(initialValue: String(goal?.target ?? 80000))
        let calendar = GoalCalculator.calendar(timeZone: novel.timeZone)
        _deadline = State(
            initialValue: goal.flatMap { GoalCalculator.date($0.deadline, calendar: calendar) }
                ?? calendar.date(byAdding: .month, value: 3, to: Date())!)
        _timeZoneID = State(initialValue: novel.timeZone)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Novel settings").font(.system(size: 20, weight: .medium))
                Text("Update the novel title and its writing goal.")
                    .foregroundStyle(TokyoNight.secondaryText)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Title").font(.system(size: 12, weight: .medium))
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
                    .foregroundStyle(TokyoNight.secondaryText)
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
                .keyboardShortcut(.defaultAction)
                .disabled(
                    title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || (goalEnabled && (Int(targetText) ?? 0) <= 0))
            }
        }
        .font(.system(size: 13))
        .padding(26)
        .frame(width: 540)
        .tint(TokyoNight.accent)
    }
}
