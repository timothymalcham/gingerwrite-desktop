import Foundation

// All SQLite access, including opening and migration, stays on this queue.
final class LibraryStore: @unchecked Sendable {
    let url: URL
    private let queue = DispatchQueue(label: "app.gingerwrite.database", qos: .userInitiated)
    private var database: Database?

    init(url: URL) { self.url = url }

    func perform<T: Sendable>(_ work: @escaping @Sendable (Database) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    if self.database == nil {
                        try FileManager.default.createDirectory(
                            at: self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                        let connection = try Database(url: self.url)
                        try Self.migrate(connection)
                        try Self.validateLibrary(connection)
                        try Self.recount(connection)
                        self.database = connection
                    }
                    continuation.resume(returning: try work(self.database!))
                } catch { continuation.resume(throwing: error) }
            }
        }
    }

    static let schemaVersion = 2

    static func migrate(_ connection: Database) throws {
        let version = try connection.scalar("PRAGMA user_version")
        guard version <= schemaVersion else {
            throw StorageError.invalid(
                "This library needs a newer Gingerwrite version. The file has not been migrated.")
        }
        guard version < schemaVersion else { return }
        if version == 0 {
            let tables = try connection.scalar("SELECT count(*) FROM sqlite_master WHERE type = 'table'")
            guard tables == 0 else {
                throw StorageError.invalid(
                    "Unrecognized library schema. Preserve this file and choose a Gingerwrite backup.")
            }
            try connection.backup(
                to: connection.url.deletingLastPathComponent().appendingPathComponent(
                    "before-migration-\(UUID().uuidString).sqlite"))
            try connection.transaction {
                for statement in schema { try connection.execute(statement) }
                try connection.execute("PRAGMA user_version = \(schemaVersion)")
            }
            return
        }
        if version == 1 {
            try validateLibrary(connection, allowedVersions: [1])
            try connection.backup(
                to: connection.url.deletingLastPathComponent().appendingPathComponent(
                    "before-migration-\(UUID().uuidString).sqlite"))
            try connection.transaction {
                try connection.execute(chapterProgressTable)
                let progressRows = try connection.query("SELECT * FROM progress")
                for row in progressRows {
                    let record = try Records.progress(row)
                    let chapters = try connection.query(
                        "SELECT chapters.id, chapters.word_count, chapters.created, chapters.updated "
                            + "FROM chapters JOIN acts ON acts.id = chapters.act_id "
                            + "WHERE acts.novel_id = ? AND chapters.revision > 0 AND chapters.word_count > 0",
                        [.text(record.novelID)])
                    var updatedToday: [(id: String, count: Int, createdToday: Bool)] = []
                    for chapterRow in chapters {
                        guard
                            let created = Double(try chapterRow.text("created")), created.isFinite,
                            let updated = Double(try chapterRow.text("updated")), updated.isFinite
                        else { continue }
                        let updatedDate = GoalCalculator.dateKey(
                            Date(timeIntervalSince1970: updated), timeZone: record.timeZone)
                        guard updatedDate == record.date else { continue }
                        let createdDate = GoalCalculator.dateKey(
                            Date(timeIntervalSince1970: created), timeZone: record.timeZone)
                        updatedToday.append(
                            (
                                id: try chapterRow.text("id"),
                                count: try chapterRow.integer("word_count", minimum: 0),
                                createdToday: createdDate == record.date
                            ))
                    }
                    if record.delta < 0 {
                        var recovered = 0
                        for chapter in updatedToday {
                            try connection.execute(
                                "INSERT OR REPLACE INTO chapter_progress VALUES (?,?,?,?,?)",
                                [
                                    .text(record.novelID), .text(chapter.id), .text(record.date),
                                    .text(record.timeZone), .integer(chapter.count),
                                ])
                            recovered += chapter.count
                        }
                        try connection.execute(
                            "UPDATE progress SET delta = ? WHERE novel_id = ? AND date = ? AND time_zone = ?",
                            [
                                .integer(recovered), .text(record.novelID), .text(record.date),
                                .text(record.timeZone),
                            ])
                    } else if record.delta == 0 {
                        let createdAndEditedToday = updatedToday.filter(\.createdToday)
                        if !createdAndEditedToday.isEmpty {
                            var recovered = 0
                            for chapter in createdAndEditedToday {
                                try connection.execute(
                                    "INSERT OR REPLACE INTO chapter_progress VALUES (?,?,?,?,?)",
                                    [
                                        .text(record.novelID), .text(chapter.id), .text(record.date),
                                        .text(record.timeZone), .integer(chapter.count),
                                    ])
                                recovered += chapter.count
                            }
                            try connection.execute(
                                "UPDATE progress SET delta = ? WHERE novel_id = ? AND date = ? AND time_zone = ?",
                                [
                                    .integer(recovered), .text(record.novelID), .text(record.date),
                                    .text(record.timeZone),
                                ])
                        }
                    } else if updatedToday.count == 1 {
                        let chapter = updatedToday[0]
                        try connection.execute(
                            "INSERT OR REPLACE INTO chapter_progress VALUES (?,?,?,?,?)",
                            [
                                .text(record.novelID), .text(chapter.id), .text(record.date),
                                .text(record.timeZone), .integer(min(record.delta, chapter.count)),
                            ])
                    }
                }
                try connection.execute("PRAGMA user_version = \(schemaVersion)")
            }
        }
    }

    static func recount(_ connection: Database) throws {
        let outdated = try connection.query(
            "SELECT id,body FROM chapters WHERE count_version != ?", [.integer(WordCounter.version)])
        guard !outdated.isEmpty else { return }
        try connection.transaction {
            for row in outdated {
                try connection.execute(
                    "UPDATE chapters SET word_count = ?, count_version = ? WHERE id = ?",
                    [
                        .integer(WordCounter.count(try row.text("body"))), .integer(WordCounter.version),
                        .text(try row.text("id")),
                    ])
            }
        }
    }
    // These strings are also the restore schema contract; concatenation preserves
    // their exact stored SQL while keeping the declarations readable.
    static let v1Schema = [
        "CREATE TABLE novels (id TEXT PRIMARY KEY, title TEXT NOT NULL, language TEXT NOT NULL, "
            + "time_zone TEXT NOT NULL, created REAL NOT NULL, updated REAL NOT NULL)",
        "CREATE TABLE acts (id TEXT PRIMARY KEY, novel_id TEXT NOT NULL REFERENCES novels(id) ON "
            + "DELETE CASCADE, title TEXT NOT NULL, position INTEGER NOT NULL, created REAL NOT NULL, "
            + "updated REAL NOT NULL, UNIQUE(novel_id, position))",
        "CREATE TABLE chapters (id TEXT PRIMARY KEY, act_id TEXT NOT NULL REFERENCES acts(id) ON "
            + "DELETE CASCADE, title TEXT NOT NULL, position INTEGER NOT NULL, body TEXT NOT NULL DEFAULT "
            + "'', revision INTEGER NOT NULL DEFAULT 0 CHECK(revision >= 0), word_count INTEGER NOT NULL "
            + "DEFAULT 0 CHECK(word_count >= 0), count_version INTEGER NOT NULL DEFAULT 1, created REAL NOT "
            + "NULL, updated REAL NOT NULL, UNIQUE(act_id, position))",
        "CREATE TABLE goals (id TEXT PRIMARY KEY, novel_id TEXT NOT NULL UNIQUE REFERENCES novels(id) "
            + "ON DELETE CASCADE, target INTEGER NOT NULL CHECK(target > 0), deadline TEXT NOT NULL, created "
            + "REAL NOT NULL, updated REAL NOT NULL)",
        "CREATE TABLE progress (novel_id TEXT NOT NULL REFERENCES novels(id) ON DELETE CASCADE, date "
            + "TEXT NOT NULL, time_zone TEXT NOT NULL, delta INTEGER NOT NULL, PRIMARY KEY(novel_id, date, "
            + "time_zone))",
    ]

    static let chapterProgressTable =
        "CREATE TABLE chapter_progress (novel_id TEXT NOT NULL REFERENCES novels(id) ON DELETE CASCADE, "
        + "chapter_id TEXT NOT NULL REFERENCES chapters(id) ON DELETE CASCADE, date TEXT NOT NULL, "
        + "time_zone TEXT NOT NULL, delta INTEGER NOT NULL CHECK(delta >= 0), PRIMARY KEY(chapter_id, "
        + "date, time_zone))"

    static let schema = v1Schema + [chapterProgressTable]

    func load(now: Date = Date()) async throws -> Library {
        try await perform { connection in
            var library = Library()
            library.novels = try connection.query("SELECT * FROM novels ORDER BY created, id").map(
                Records.novel)
            library.acts = try connection.query("SELECT * FROM acts ORDER BY position").map(Records.act)
            library.chapters = try connection.query(
                "SELECT id,act_id,title,position,revision,word_count,count_version,created,updated FROM "
                    + "chapters ORDER BY position"
            ).map(Records.chapterSummary)
            for row in try connection.query("SELECT * FROM goals") {
                let record = try Records.goal(row)
                library.goals[record.novelID] = record.goal
            }
            for novel in library.novels {
                let dateKey = GoalCalculator.dateKey(now, timeZone: novel.timeZone)
                let rows = try connection.query(
                    "SELECT * FROM progress WHERE novel_id = ? AND date = ? AND time_zone = ?",
                    [.text(novel.id), .text(dateKey), .text(novel.timeZone)])
                // The primary key permits at most one entry. Decode before using the delta;
                // SQLite SUM would silently coerce malformed text to zero.
                library.progress[novel.id] = max(0, try rows.first.map(Records.progress)?.delta ?? 0)
                let chapterRows = try connection.query(
                    "SELECT * FROM chapter_progress WHERE novel_id = ? AND date = ? AND time_zone = ?",
                    [.text(novel.id), .text(dateKey), .text(novel.timeZone)])
                for row in chapterRows {
                    let record = try Records.chapterProgress(row)
                    library.chapterProgress[record.chapterID] = record.delta
                }
            }
            return library
        }
    }

    func loadChapter(id: String) async throws -> Chapter {
        try await perform { connection in
            guard let row = try connection.query("SELECT * FROM chapters WHERE id = ?", [.text(id)]).first
            else {
                throw StorageError.invalid("Chapter no longer exists. Export the unsaved buffer.")
            }
            return try Records.chapter(row)
        }
    }

    func exportNovel(id: String) async throws -> String {
        try await perform { connection in
            guard let row = try connection.query("SELECT * FROM novels WHERE id = ?", [.text(id)]).first
            else {
                throw StorageError.invalid("Novel no longer exists")
            }
            let novel = try Records.novel(row)
            let acts = try connection.query(
                "SELECT * FROM acts WHERE novel_id = ? ORDER BY position", [.text(id)]
            )
            .map(Records.act)
            let chapters = try connection.query(
                "SELECT chapters.* FROM chapters JOIN acts ON acts.id = chapters.act_id WHERE acts.novel_id = "
                    + "? ORDER BY acts.position, chapters.position",
                [.text(id)]
            ).map(Records.chapter)
            return ManuscriptExport.text(novel: novel, acts: acts, chapters: chapters)
        }
    }

    func createNovel(
        title: String, document: ImportedDocument? = nil,
        timeZone: String = TimeZone.current.identifier
    ) async throws -> String {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw StorageError.invalid("Enter a novel title.") }
        return try await perform { connection in
            let novelID = UUID().uuidString
            let actIDs = (0..<3).map { _ in UUID().uuidString }
            let chapterID = UUID().uuidString
            let now = Date().timeIntervalSince1970
            let chapterTitle = document?.chapterTitle ?? "Chapter 1"
            let body = document?.body ?? ""
            try connection.transaction {
                try connection.execute(
                    "INSERT INTO novels VALUES (?,?, 'en',?,?,?)",
                    [.text(novelID), .text(title), .text(timeZone), .real(now), .real(now)])
                for (position, actID) in actIDs.enumerated() {
                    try connection.execute(
                        "INSERT INTO acts VALUES (?,?,?,?,?,?)",
                        [
                            .text(actID), .text(novelID), .text("Act \(position + 1)"),
                            .integer(position), .real(now), .real(now),
                        ])
                }
                try connection.execute(
                    "INSERT INTO chapters (id,act_id,title,position,body,word_count,count_version,created,updated) "
                        + "VALUES (?,?,?,0,?,?,?,?,?)",
                    [
                        .text(chapterID), .text(actIDs[0]), .text(chapterTitle), .text(body),
                        .integer(WordCounter.count(body)), .integer(WordCounter.version), .real(now),
                        .real(now),
                    ])
            }
            return novelID
        }
    }

    enum Entity: String, Sendable { case novels, acts, chapters }

    func rename(_ entity: Entity, id: String, title: String) async throws {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw StorageError.invalid("Enter a title.")
        }
        try await perform {
            try $0.execute(
                "UPDATE \(entity.rawValue) SET title = ?, updated = ? WHERE id = ?",
                [.text(title), .real(Date().timeIntervalSince1970), .text(id)])
        }
    }

    func addAct(novelID: String) async throws {
        try await perform { connection in
            let now = Date().timeIntervalSince1970
            try connection.transaction {
                let position = try connection.scalar(
                    "SELECT COALESCE(MAX(position),-1)+1 FROM acts WHERE novel_id = ?", [.text(novelID)])
                try connection.execute(
                    "INSERT INTO acts VALUES (?,?,?,?,?,?)",
                    [
                        .text(UUID().uuidString), .text(novelID), .text("New act"), .integer(position),
                        .real(now), .real(now),
                    ])
            }
        }
    }

    func addChapter(actID: String) async throws -> String {
        try await perform { connection in
            let id = UUID().uuidString
            let now = Date().timeIntervalSince1970
            try connection.transaction {
                let position = try connection.scalar(
                    "SELECT COALESCE(MAX(position),-1)+1 FROM chapters WHERE act_id = ?", [.text(actID)])
                try connection.execute(
                    "INSERT INTO chapters (id,act_id,title,position,created,updated) VALUES (?,?,?,?,?,?)",
                    [
                        .text(id), .text(actID), .text("New chapter"), .integer(position), .real(now),
                        .real(now),
                    ])
            }
            return id
        }
    }

    func save(chapterID: String, body: String, expectedRevision: Int, now: Date = Date()) async throws
        -> Chapter
    {
        try await perform { connection in
            try connection.transaction {
                guard
                    let row = try connection.query("SELECT * FROM chapters WHERE id = ?", [.text(chapterID)])
                        .first
                else { throw StorageError.invalid("Chapter no longer exists. Export the unsaved buffer.") }
                let previousChapter = try Records.chapter(row)
                // Idempotent retry after an acknowledged or uncertain commit.
                if TextIdentity.equal(previousChapter.body, body) { return previousChapter }
                guard previousChapter.revision == expectedRevision else { throw StorageError.conflict }
                let count = WordCounter.count(body)
                try connection.execute(
                    "UPDATE chapters SET body = ?, revision = revision + 1, word_count = ?, count_version = ?, "
                        + "updated = ? WHERE id = ?",
                    [
                        .text(body), .integer(count), .integer(WordCounter.version),
                        .real(now.timeIntervalSince1970), .text(chapterID),
                    ])
                try Self.recordChapterProgress(
                    connection, actID: previousChapter.summary.actID, chapterID: chapterID,
                    delta: count - previousChapter.wordCount, now: now)
                var summary = previousChapter.summary
                summary.revision += 1
                summary.wordCount = count
                return Chapter(summary: summary, body: body)
            }
        }
    }

    private static func recordChapterProgress(
        _ connection: Database, actID: String, chapterID: String, delta: Int, now: Date
    ) throws {
        guard
            let novel = try connection.query(
                "SELECT novels.* FROM novels JOIN acts ON acts.novel_id = novels.id WHERE acts.id = ?",
                [.text(actID)]
            ).first
        else { throw StorageError.invalid("Missing owning novel") }
        let owner = try Records.novel(novel)
        let timeZoneID = owner.timeZone
        let id = owner.id
        let dateKey = GoalCalculator.dateKey(now, timeZone: timeZoneID)
        if let row = try connection.query(
            "SELECT * FROM progress WHERE novel_id = ? AND date = ? AND time_zone = ?",
            [.text(id), .text(dateKey), .text(timeZoneID)]
        ).first {
            _ = try Records.progress(row)
        }
        let previousChapterDelta: Int
        if let row = try connection.query(
            "SELECT * FROM chapter_progress WHERE chapter_id = ? AND date = ? AND time_zone = ?",
            [.text(chapterID), .text(dateKey), .text(timeZoneID)]
        ).first {
            previousChapterDelta = try Records.chapterProgress(row).delta
        } else {
            previousChapterDelta = 0
        }
        let updatedChapterDelta = max(0, previousChapterDelta + delta)
        let appliedDelta = updatedChapterDelta - previousChapterDelta
        try connection.execute(
            "INSERT INTO chapter_progress VALUES (?,?,?,?,?) ON CONFLICT(chapter_id,date,time_zone) "
                + "DO UPDATE SET delta = ?",
            [
                .text(id), .text(chapterID), .text(dateKey), .text(timeZoneID),
                .integer(updatedChapterDelta), .integer(updatedChapterDelta),
            ])
        try connection.execute(
            "UPDATE novels SET updated = ? WHERE id = ?", [.real(now.timeIntervalSince1970), .text(id)])
        try connection.execute(
            "INSERT INTO progress VALUES (?,?,?,?) ON CONFLICT(novel_id,date,time_zone) DO UPDATE SET "
                + "delta = MAX(0, MAX(0, delta) + ?)",
            [
                .text(id), .text(dateKey), .text(timeZoneID),
                .integer(max(0, appliedDelta)), .integer(appliedDelta),
            ])
    }

    func reorder(_ entity: Entity, parentID: String, ids: [String]) async throws {
        guard entity != .novels else { throw StorageError.invalid("Novels cannot be reordered") }
        try await perform { connection in
            try connection.transaction {
                try Self.reorder(connection, entity: entity, parentID: parentID, ids: ids)
            }
        }
    }

    private static func reorder(_ connection: Database, entity: Entity, parentID: String, ids: [String])
        throws
    {
        let parent = entity == .acts ? "novel_id" : "act_id"
        let current = try connection.query(
            "SELECT id FROM \(entity.rawValue) WHERE \(parent) = ?", [.text(parentID)]
        )
        .map { try $0.text("id") }
        guard Set(current) == Set(ids), ids.count == current.count else {
            throw StorageError.invalid("Ordering must contain every item exactly once")
        }
        try connection.execute(
            "UPDATE \(entity.rawValue) SET position = -position - 1 WHERE \(parent) = ?", [.text(parentID)])
        for (position, id) in ids.enumerated() {
            try connection.execute(
                "UPDATE \(entity.rawValue) SET position = ?, updated = ? WHERE id = ?",
                [.integer(position), .real(Date().timeIntervalSince1970), .text(id)])
        }
    }

    func moveChapter(id: String, to actID: String) async throws {
        try await perform { connection in
            try connection.transaction {
                guard
                    let source = try connection.query(
                        "SELECT acts.novel_id, chapters.act_id FROM chapters JOIN acts ON acts.id = chapters.act_id "
                            + "WHERE chapters.id = ?",
                        [.text(id)]
                    ).first,
                    let target = try connection.query(
                        "SELECT novel_id FROM acts WHERE id = ?", [.text(actID)]
                    ).first,
                    source["novel_id"] == target["novel_id"]
                else { throw StorageError.invalid("Chapters can only move between acts of the same novel") }
                if source["act_id"] == actID { return }
                let position = try connection.scalar(
                    "SELECT COALESCE(MAX(position),-1)+1 FROM chapters WHERE act_id = ?", [.text(actID)])
                try connection.execute(
                    "UPDATE chapters SET act_id = ?, position = ?, updated = ? WHERE id = ?",
                    [.text(actID), .integer(position), .real(Date().timeIntervalSince1970), .text(id)])
            }
        }
    }

    func delete(_ entity: Entity, id: String, includingChapters: Bool = false, now: Date = Date())
        async throws
    {
        try await perform { connection in
            try connection.transaction {
                if entity == .chapters {
                    let rows = try connection.query(
                        "SELECT * FROM chapter_progress WHERE chapter_id = ?", [.text(id)])
                    for row in rows {
                        let record = try Records.chapterProgress(row)
                        try connection.execute(
                            "UPDATE progress SET delta = MAX(0, delta - ?) "
                                + "WHERE novel_id = ? AND date = ? AND time_zone = ?",
                            [
                                .integer(record.delta), .text(record.novelID), .text(record.date),
                                .text(record.timeZone),
                            ])
                    }
                }
                if entity == .acts {
                    let count = try connection.scalar(
                        "SELECT count(*) FROM chapters WHERE act_id = ?", [.text(id)])
                    guard count == 0 || includingChapters else {
                        throw StorageError.invalid(
                            "Move this act's chapters elsewhere or explicitly delete the act and its chapters."
                        )
                    }
                    let rows = try connection.query(
                        "SELECT cp.* FROM chapter_progress cp JOIN chapters c ON c.id = cp.chapter_id "
                            + "WHERE c.act_id = ?", [.text(id)])
                    for row in rows {
                        let record = try Records.chapterProgress(row)
                        try connection.execute(
                            "UPDATE progress SET delta = MAX(0, delta - ?) "
                                + "WHERE novel_id = ? AND date = ? AND time_zone = ?",
                            [
                                .integer(record.delta), .text(record.novelID), .text(record.date),
                                .text(record.timeZone),
                            ])
                    }
                }
                try connection.execute("DELETE FROM \(entity.rawValue) WHERE id = ?", [.text(id)])
            }
        }
    }

    func setGoal(novelID: String, goal: WritingGoal?, timeZone: String) async throws {
        guard TimeZone(identifier: timeZone) != nil else {
            throw StorageError.invalid("Choose a valid time zone")
        }
        if let goal,
            GoalCalculator.calculate(
                goal: goal, words: 0, now: Date(), calendar: GoalCalculator.calendar(timeZone: timeZone))
                == nil
        {
            throw StorageError.invalid("Enter a positive target and valid deadline")
        }
        try await perform { connection in
            try connection.transaction {
                let now = Date().timeIntervalSince1970
                try connection.execute(
                    "UPDATE novels SET time_zone = ?, updated = ? WHERE id = ?",
                    [.text(timeZone), .real(now), .text(novelID)])
                if let goal {
                    try connection.execute(
                        "INSERT INTO goals VALUES (?,?,?,?,?,?) ON CONFLICT(novel_id) DO UPDATE SET target = "
                            + "excluded.target, deadline = excluded.deadline, updated = excluded.updated",
                        [
                            .text(UUID().uuidString), .text(novelID), .integer(goal.target),
                            .text(goal.deadline), .real(now), .real(now),
                        ])
                } else {
                    try connection.execute("DELETE FROM goals WHERE novel_id = ?", [.text(novelID)])
                }
            }
        }
    }

    func backup(to url: URL) async throws { try await perform { try $0.backup(to: url) } }

    func automaticBackup() async throws {
        let folder = url.deletingLastPathComponent().appendingPathComponent("Backups")
        try await perform { connection in
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let files = try FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.creationDateKey]
            ).filter { $0.pathExtension == "sqlite" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            let destination = folder.appendingPathComponent(
                "automatic-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString).sqlite")
            try connection.backup(to: destination)
            for file in files.prefix(max(0, files.count - 6)) { try FileManager.default.removeItem(at: file) }
        }
    }

    static func validateLibrary(
        _ connection: Database, allowedVersions: Set<Int> = [schemaVersion]
    ) throws {
        try connection.verify()
        let version = try connection.scalar("PRAGMA user_version")
        guard allowedVersions.contains(version) else {
            throw StorageError.invalid("Backup schema is unsupported")
        }
        let expectedStatements = version == 1 ? v1Schema : schema
        for statement in expectedStatements {
            let table = statement.split(separator: " ")[2]
            let actual = try connection.query(
                "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?", [.text(String(table))]
            ).first?["sql"]
            guard actual == statement else {
                throw StorageError.invalid("Backup has unsupported schema constraints")
            }
        }
        for row in try connection.query("SELECT * FROM novels") { _ = try Records.novel(row) }
        for row in try connection.query("SELECT * FROM acts") { _ = try Records.act(row) }
        for row in try connection.query("SELECT * FROM chapters") {
            let chapter = try Records.chapter(row)
            if try row.integer("count_version") == WordCounter.version,
                WordCounter.count(chapter.body) != chapter.wordCount
            {
                throw StorageError.invalid("Backup contains inconsistent word counts")
            }
        }
        for row in try connection.query("SELECT * FROM goals") { _ = try Records.goal(row) }
        for row in try connection.query("SELECT * FROM progress") { _ = try Records.progress(row) }
        if version >= 2 {
            for row in try connection.query("SELECT * FROM chapter_progress") {
                _ = try Records.chapterProgress(row)
            }
        }
    }

    func restore(from candidateURL: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    guard
                        candidateURL.standardizedFileURL.resolvingSymlinksInPath()
                            != self.url.standardizedFileURL.resolvingSymlinksInPath()
                    else { throw StorageError.invalid("Choose a backup, not the live library") }
                    let source = try Database(url: candidateURL, readOnly: true)
                    try Self.validateLibrary(source, allowedVersions: [1, Self.schemaVersion])
                    let folder = self.url.deletingLastPathComponent()
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let stagedLibraryURL = folder.appendingPathComponent(
                        "restore-stage-\(UUID().uuidString).sqlite")
                    try source.backup(to: stagedLibraryURL)
                    defer { try? FileManager.default.removeItem(at: stagedLibraryURL) }
                    let preservedLibraryURL = folder.appendingPathComponent(
                        "before-restore-\(UUID().uuidString).sqlite")
                    if let current = self.database {
                        try current.backup(to: preservedLibraryURL)
                        try current.close()
                        self.database = nil
                    } else if FileManager.default.fileExists(atPath: self.url.path) {
                        // A damaged library might not open. Preserve its raw database and sidecars
                        // in a separate folder before allowing recovery from a healthy backup.
                        let recoveryDirectory = folder.appendingPathComponent(
                            "damaged-library-\(UUID().uuidString)")
                        try FileManager.default.createDirectory(
                            at: recoveryDirectory, withIntermediateDirectories: true)
                        for suffix in ["", "-wal", "-shm"] {
                            let file = URL(fileURLWithPath: self.url.path + suffix)
                            if FileManager.default.fileExists(atPath: file.path) {
                                try FileManager.default.copyItem(
                                    at: file,
                                    to: recoveryDirectory.appendingPathComponent(file.lastPathComponent))
                            }
                        }
                    }
                    // No connection may retain the old WAL after the replacement.
                    for suffix in ["-wal", "-shm"] {
                        let sidecar = URL(fileURLWithPath: self.url.path + suffix)
                        if FileManager.default.fileExists(atPath: sidecar.path) {
                            try FileManager.default.removeItem(at: sidecar)
                        }
                    }
                    if FileManager.default.fileExists(atPath: self.url.path) {
                        _ = try FileManager.default.replaceItemAt(self.url, withItemAt: stagedLibraryURL)
                    } else {
                        try FileManager.default.moveItem(at: stagedLibraryURL, to: self.url)
                    }
                    let restoredDatabase = try Database(url: self.url)
                    try Self.migrate(restoredDatabase)
                    try Self.validateLibrary(restoredDatabase)
                    try Self.recount(restoredDatabase)
                    self.database = restoredDatabase
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
    }
}
