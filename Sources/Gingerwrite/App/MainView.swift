import SwiftUI

struct MainView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var editor: SaveCoordinator
    @AppStorage("writingSize") var writingSize = 17.0
    @AppStorage("spelling") var spelling = true
    @AppStorage("correction") var correction = false
    @State private var rename: RenameRequest?
    @State private var deletion: DeleteRequest?
    @State private var goalPresented = false
    @State private var outlineVisible = true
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
    var body: some View {
        HStack(spacing: 0) {
            if outlineVisible && !model.focusMode {
                sidebar.frame(width: 250)
                Divider()
            }
            VStack(spacing: 0) {
                if !model.focusMode {
                    header
                    Divider()
                }
                if let chapter = editor.chapter {
                    NativeEditor(
                        chapterID: chapter.id, initialBody: editor.body, size: writingSize,
                        spelling: spelling, correction: correction, isEditable: model.canEdit,
                        changed: { editor.edit($0, composing: $1) }, compositionChanged: editor.setComposition
                    )
                    .id(editor.sessionID)
                    .frame(maxWidth: 880)
                    .frame(maxWidth: .infinity)
                    .background(Color(nsColor: .textBackgroundColor))
                } else {
                    ContentUnavailableView {
                        Label(
                            model.novel == nil ? "A place for your next novel" : "Ready for a new chapter",
                            systemImage: "book.closed")
                    } description: {
                        Text("Your writing stays on this Mac.")
                    } actions: {
                        if model.novel == nil {
                            Button("Create a novel") { model.newNovel(title: "Untitled novel") }.buttonStyle(
                                .borderedProminent)
                        } else if let act = model.acts.first {
                            Button("Add chapter") { model.addChapter(act) }
                        } else {
                            Button("Add act") {
                                if let id = model.novelID {
                                    model.run {
                                        try await model.store.addAct(novelID: id)
                                        return .current
                                    }
                                }
                            }
                        }
                    }
                }
                if !model.ready {
                    HStack {
                        Text("Reload the library to resume editing.")
                        Button("Reload Library") { Task { await model.reloadLibrary() } }.disabled(model.busy)
                    }.padding(12)
                }
                if editor.errorMessage != nil {
                    HStack {
                        Label(editor.status, systemImage: "exclamationmark.triangle")
                        Button("Retry Save") { Task { _ = await editor.flush() } }
                        Button("Export Buffer…") { model.exportBuffer() }
                    }.padding(12).background(Color(nsColor: .controlBackgroundColor))
                }
                if !model.focusMode {
                    Divider()
                    footer
                }
            }
        }
        .background(WindowCloseGuard(model: model))
        .font(.custom("DMMono-Regular", size: 13))
        .frame(minWidth: 760, minHeight: 480)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    outlineVisible.toggle()
                    model.focusMode = false
                } label: {
                    Label("Toggle outline", systemImage: "sidebar.left")
                }
            }
            ToolbarItem {
                Button {
                    model.focusMode.toggle()
                } label: {
                    Label(
                        model.focusMode ? "Leave focus mode" : "Focus mode",
                        systemImage: model.focusMode
                            ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                }
            }
        }
        .sheet(item: $rename) { request in
            RenameSheet(title: request.title) { title in
                model.run {
                    try await model.store.rename(request.entity, id: request.id, title: title)
                    return .current
                }
            }
        }
        .sheet(isPresented: $goalPresented) {
            if let novel = model.novel {
                GoalSheet(novel: novel, goal: model.library.goals[novel.id]) { goal, zone in
                    model.run {
                        try await model.store.setGoal(novelID: novel.id, goal: goal, timeZone: zone)
                        return .current
                    }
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
                "This permanently removes the item and all its chapters from the live library. Retained backups may still contain this writing."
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
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("LIBRARY").font(.custom("DMMono-Regular", size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button {
                    model.newNovel(title: "Untitled novel")
                } label: {
                    Image(systemName: "plus")
                }.help("New novel").accessibilityLabel("New novel")
            }.padding()
            Picker("Novel", selection: Binding(get: { model.novelID ?? "" }, set: { model.selectNovel($0) }))
            {
                if model.library.novels.isEmpty { Text("No novels").tag("") }
                ForEach(model.library.novels) { Text($0.title).tag($0.id) }
            }.labelsHidden().padding(.horizontal).disabled(!model.canEdit)
            if let novel = model.novel {
                HStack {
                    Menu("Novel") {
                        Button("Rename…") {
                            rename = .init(id: novel.id, entity: .novels, title: novel.title)
                        }
                        Button("Export Text…") { model.exportNovel() }
                        Button("Delete Novel…", role: .destructive) {
                            deletion = .init(id: novel.id, entity: .novels, title: novel.title)
                        }
                    }
                    Button("Add Act") {
                        model.run {
                            try await model.store.addAct(novelID: novel.id)
                            return .current
                        }
                    }
                }.padding()
            }
            List {
                ForEach(model.acts) { act in
                    Section {
                        ForEach(model.chapters(in: act)) { chapter in
                            Button {
                                model.selectChapter(chapter)
                            } label: {
                                HStack {
                                    Image(systemName: "doc.text").foregroundStyle(.secondary)
                                    Text(chapter.title).lineLimit(2)
                                    Spacer()
                                }.padding(.vertical, 4).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(
                                chapter.id == editor.chapter?.id ? Color.accentColor.opacity(0.16) : .clear
                            )
                            .accessibilityAddTraits(chapter.id == editor.chapter?.id ? .isSelected : [])
                            .contextMenu {
                                Button("Rename…") {
                                    rename = .init(id: chapter.id, entity: .chapters, title: chapter.title)
                                }
                                Button("Move Up") {
                                    model.reorder(.chapters, id: chapter.id, parentID: act.id, direction: -1)
                                }.disabled(model.chapters(in: act).first?.id == chapter.id)
                                Button("Move Down") {
                                    model.reorder(.chapters, id: chapter.id, parentID: act.id, direction: 1)
                                }.disabled(model.chapters(in: act).last?.id == chapter.id)
                                Menu("Move to Act") {
                                    ForEach(model.acts.filter { $0.id != act.id }) { target in
                                        Button(target.title) {
                                            model.run {
                                                try await model.store.moveChapter(
                                                    id: chapter.id, to: target.id)
                                                return .current
                                            }
                                        }
                                    }
                                }
                                Button("Delete Chapter…", role: .destructive) {
                                    deletion = .init(id: chapter.id, entity: .chapters, title: chapter.title)
                                }
                            }
                        }
                        Button {
                            model.addChapter(act)
                        } label: {
                            Label("Add chapter", systemImage: "plus")
                        }.foregroundStyle(.secondary)
                    } header: {
                        HStack {
                            Text(act.title)
                            Spacer()
                            Menu {
                                Button("Rename…") {
                                    rename = .init(id: act.id, entity: .acts, title: act.title)
                                }
                                Button("Move Up") {
                                    model.reorder(.acts, id: act.id, parentID: act.novelID, direction: -1)
                                }.disabled(model.acts.first?.id == act.id)
                                Button("Move Down") {
                                    model.reorder(.acts, id: act.id, parentID: act.novelID, direction: 1)
                                }.disabled(model.acts.last?.id == act.id)
                                Button("Delete Act and Chapters…", role: .destructive) {
                                    deletion = .init(id: act.id, entity: .acts, title: act.title)
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                            }.menuStyle(.borderlessButton).fixedSize().accessibilityLabel(
                                "Actions for \(act.title)")
                        }
                    }
                }
            }.listStyle(.sidebar).disabled(!model.canEdit)
            HStack {
                Menu("Library Safety") {
                    Button("Back Up…") { model.backup() }
                    Button("Restore…") { model.restore() }
                    Button("Show Local Library") {
                        NSWorkspace.shared.activateFileViewerSelecting([model.store.url])
                    }
                }
            }.padding()
        }.background(Color(nsColor: .windowBackgroundColor))
    }
    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(model.novel?.title ?? "Gingerwrite").font(.custom("DMMono-Regular", size: 11))
                    .foregroundStyle(.secondary)
                Text(
                    model.library.chapters.first(where: { $0.id == editor.chapter?.id })?.title
                        ?? "Manuscript"
                ).font(.custom("DMMono-Regular", size: 17))
            }
            Spacer()
            Text(editor.status).font(.custom("DMMono-Regular", size: 11)).foregroundStyle(.secondary)
                .accessibilityLabel("Save status: \(editor.status)")
        }.padding(.horizontal, 30).padding(.vertical, 18)
    }
    private var footer: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("\(editor.liveCount.formatted()) chapter words")
                Text("·").foregroundStyle(.secondary)
                Text("\(model.total.formatted()) manuscript words")
                Spacer()
                Button(model.library.goals[model.novelID ?? ""] == nil ? "Set a goal…" : "Edit goal…") {
                    goalPresented = true
                }.disabled(model.novel == nil)
            }
            if let novel = model.novel, let goal = model.library.goals[novel.id],
                let status = GoalCalculator.calculate(
                    goal: goal, words: model.total, now: model.now,
                    calendar: GoalCalculator.calendar(timeZone: novel.timeZone))
            {
                HStack {
                    if status.state == .complete {
                        Label("Goal complete · 0/day required", systemImage: "checkmark.circle")
                    } else if status.state == .overdue {
                        Text("\(status.remaining.formatted()) remaining · Deadline passed")
                    } else {
                        Text(
                            "\(status.remaining.formatted()) remaining · Required daily pace: \(status.pace!.formatted())/day"
                        )
                    }
                    Spacer()
                    let delta =
                        model.library.progress[novel.id, default: 0]
                        + (editor.liveCount - (editor.chapter?.wordCount ?? 0))
                    Text("Today's net word change: \(delta > 0 ? "+" : "")\(delta)")
                }.foregroundStyle(.secondary)
            }
        }.font(.custom("DMMono-Regular", size: 11)).padding(.horizontal, 24).padding(.vertical, 14)
    }
}

struct RenameSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var title: String
    let save: (String) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Rename").font(.custom("DMMono-Regular", size: 18))
            PlainField(label: "Title", text: $title)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    save(title)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(
                    title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.font(.custom("DMMono-Regular", size: 13)).padding(24).frame(width: 400)
    }
}

struct GoalSheet: View {
    @Environment(\.dismiss) private var dismiss
    let novel: Novel
    let save: (WritingGoal?, String) -> Void
    @State private var targetText: String
    @State private var deadline: Date
    @State private var timeZoneID: String
    init(novel: Novel, goal: WritingGoal?, save: @escaping (WritingGoal?, String) -> Void) {
        self.novel = novel
        self.save = save
        _targetText = State(initialValue: String(goal?.target ?? 80000))
        let calendar = GoalCalculator.calendar(timeZone: novel.timeZone)
        _deadline = State(
            initialValue: goal.flatMap { GoalCalculator.date($0.deadline, calendar: calendar) }
                ?? calendar.date(byAdding: .month, value: 3, to: Date())!)
        _timeZoneID = State(initialValue: novel.timeZone)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("A finish line for your novel").font(.custom("DMMono-Regular", size: 18))
            Text(
                "Existing manuscript words count toward your target. The required daily pace adjusts as you write and days pass."
            ).foregroundStyle(.secondary)
            HStack {
                Text("Total target words")
                PlainField(label: "Total target words", text: $targetText)
            }
            DatePicker("Deadline", selection: $deadline, displayedComponents: .date).environment(
                \.timeZone, TimeZone(identifier: timeZoneID) ?? .current)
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
            Text("Changing time zone affects future daily progress only.").font(
                .custom("DMMono-Regular", size: 11)
            ).foregroundStyle(.secondary)
            HStack {
                Button("Remove Goal") {
                    save(nil, timeZoneID)
                    dismiss()
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save Goal") {
                    save(
                        WritingGoal(
                            target: Int(targetText)!,
                            deadline: GoalCalculator.dateKey(deadline, timeZone: timeZoneID)),
                        timeZoneID)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled((Int(targetText) ?? 0) <= 0)
            }
        }.font(.custom("DMMono-Regular", size: 13)).padding(24).frame(width: 530)
    }
}
