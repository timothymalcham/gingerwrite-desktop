import XCTest

@testable import Gingerwrite

final class PersistenceTests: XCTestCase {
    var temporaryDirectory: URL!
    var store: LibraryStore!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        store = LibraryStore(url: temporaryDirectory.appendingPathComponent("Library.sqlite"))
    }

    override func tearDownWithError() throws {
        store = nil
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }

    func testSaveRelaunchRetryConflictAndExactUnicode() async throws {
        let id = try await store.createNovel(title: "Novel", timeZone: "UTC")
        let initial = try await store.load()
        XCTAssertEqual(initial.acts.map(\.title), ["Act 1", "Act 2", "Act 3"])
        let chapter = try XCTUnwrap(initial.chapters.first)
        let body = "cafe\u{301}\r\n你好 👨‍👩‍👧‍👦\u{0} fin\n"
        let now = ISO8601DateFormatter().date(from: "2026-09-13T12:00:00Z")!
        let saved = try await store.save(chapterID: chapter.id, body: body, expectedRevision: 0, now: now)
        XCTAssertEqual(saved.revision, 1)
        let retry = try await store.save(chapterID: chapter.id, body: body, expectedRevision: 0, now: now)
        XCTAssertEqual(retry.revision, 1)
        do {
            _ = try await store.save(chapterID: chapter.id, body: "stale", expectedRevision: 0)
            XCTFail("Must reject stale write")
        } catch {}
        let reopened = try await LibraryStore(url: store.url).load(now: now)
        let reopenedDocument = try await LibraryStore(url: store.url).loadChapter(id: chapter.id)
        XCTAssertEqual(Array(reopenedDocument.body.utf8), Array(body.utf8))
        XCTAssertEqual(reopened.progress[id], saved.wordCount)
        try await store.rename(.chapters, id: chapter.id, title: "Renamed")
        let renamed = try await store.load(now: now)
        XCTAssertEqual(renamed.chapters[0].revision, 1)
        let databaseSettings = try await store.perform { connection in
            (
                foreignKeysEnabled: try connection.scalar("PRAGMA foreign_keys"),
                journalMode: try connection.query("PRAGMA journal_mode").first?.values.first,
                busyTimeoutMilliseconds: try connection.scalar("PRAGMA busy_timeout"),
                sqliteVersion: try connection.query("SELECT sqlite_version()").first?.values.first
            )
        }
        XCTAssertEqual(databaseSettings.foreignKeysEnabled, 1)
        XCTAssertEqual(databaseSettings.journalMode, "wal")
        XCTAssertEqual(databaseSettings.busyTimeoutMilliseconds, 3000)
        print("SQLite runtime: \(databaseSettings.sqliteVersion ?? "unknown")")
    }

    func testCreateNovelAtomicallyImportsStartingDocumentWithoutWritingProgress() async throws {
        let body = "# Opening\n\nThe river carried the light."
        let document = ImportedDocument(
            sourceName: "Opening.md", chapterTitle: "Opening", body: body, format: .markdown)
        let novelID = try await store.createNovel(title: "  Imported novel  ", document: document)
        let library = try await store.load()
        let chapter = try XCTUnwrap(library.chapters.first)

        XCTAssertEqual(library.novels.first?.title, "Imported novel")
        XCTAssertEqual(
            library.acts.filter { $0.novelID == novelID }.map(\.title), ["Act 1", "Act 2", "Act 3"])
        XCTAssertEqual(chapter.title, "Opening")
        XCTAssertEqual(chapter.wordCount, WordCounter.count(body))
        XCTAssertEqual(library.progress[novelID], 0)
        let importedChapter = try await store.loadChapter(id: chapter.id)
        XCTAssertEqual(importedChapter.body, body)
    }

    func testNormalizationOnlyChangeIsNotLost() async throws {
        _ = try await store.createNovel(title: "N")
        let chapter = try await store.load().chapters[0]
        let composed = "caf\u{e9}"
        let decomposed = "cafe\u{301}"
        XCTAssertEqual(composed, decomposed)  // Swift's semantic equality is unsuitable here.
        _ = try await store.save(chapterID: chapter.id, body: composed, expectedRevision: 0)
        let saved = try await store.save(chapterID: chapter.id, body: decomposed, expectedRevision: 1)
        XCTAssertEqual(saved.revision, 2)
        let reopened = try await store.loadChapter(id: chapter.id)
        XCTAssertEqual(Array(reopened.body.utf8), Array(decomposed.utf8))
    }

    func testRecountDoesNotCreateWritingProgress() async throws {
        let id = try await store.createNovel(title: "N")
        let chapter = try await store.load().chapters[0]
        _ = try await store.save(chapterID: chapter.id, body: "one two three", expectedRevision: 0)
        try await store.perform { connection in
            try connection.execute("UPDATE chapters SET count_version = 0, word_count = 99")
            try LibraryStore.recount(connection)
        }
        let state = try await store.load()
        XCTAssertEqual(state.chapters[0].wordCount, 3)
        XCTAssertEqual(state.chapters[0].revision, 1)
        XCTAssertEqual(state.progress[id], 3)
    }

    func testRestoreWhenLiveLibraryCannotOpen() async throws {
        _ = try await store.createNovel(title: "Recovered")
        let backup = temporaryDirectory.appendingPathComponent("healthy.sqlite")
        try await store.backup(to: backup)
        let damagedURL = temporaryDirectory.appendingPathComponent("damaged.sqlite")
        try Data("damaged".utf8).write(to: damagedURL)
        let damaged = LibraryStore(url: damagedURL)
        do {
            _ = try await damaged.load()
            XCTFail()
        } catch {}
        try await damaged.restore(from: backup)
        let result = try await damaged.load()
        XCTAssertEqual(result.novels[0].title, "Recovered")
    }

    func testStructureTransactionsAndProgress() async throws {
        let novel = try await store.createNovel(title: "A")
        let first = try await store.load()
        let act = first.acts[0]
        let chapter = first.chapters[0]
        _ = try await store.save(chapterID: chapter.id, body: "one two three", expectedRevision: 0)
        let second = try await store.addChapter(actID: act.id)
        try await store.reorder(.chapters, parentID: act.id, ids: [second, chapter.id])
        do {
            try await store.reorder(.chapters, parentID: act.id, ids: [second, second])
            XCTFail()
        } catch {}
        var state = try await store.load()
        XCTAssertEqual(state.chapters.map(\.id), [second, chapter.id])
        do {
            try await store.delete(.acts, id: act.id)
            XCTFail()
        } catch {}
        try await store.addAct(novelID: novel)
        state = try await store.load()
        let target = try XCTUnwrap(state.acts.first { $0.id != act.id })
        try await store.moveChapter(id: chapter.id, to: target.id)
        let otherNovel = try await store.createNovel(title: "B")
        state = try await store.load()
        let otherAct = try XCTUnwrap(state.acts.first { $0.novelID == otherNovel })
        do {
            try await store.moveChapter(id: chapter.id, to: otherAct.id)
            XCTFail()
        } catch {}
        try await store.delete(.acts, id: target.id, includingChapters: true)
        state = try await store.load()
        XCTAssertEqual(state.progress[novel], 0)
        XCTAssertFalse(state.chapters.contains { $0.id == chapter.id })
    }

    func testDeletingImportedChapterNeverDrivesDailyProgressNegative() async throws {
        let imported = ImportedDocument(
            sourceName: "Draft.md", chapterTitle: "Draft", body: String(repeating: "word ", count: 1000),
            format: .markdown)
        let novelID = try await store.createNovel(title: "Imported", document: imported)
        let initial = try await store.load()
        let act = try XCTUnwrap(initial.acts.first)
        let importedChapter = try XCTUnwrap(initial.chapters.first)
        let freshChapterID = try await store.addChapter(actID: act.id)

        try await store.delete(.chapters, id: importedChapter.id)
        let afterDelete = try await store.load()
        XCTAssertEqual(afterDelete.progress[novelID], 0)

        _ = try await store.save(
            chapterID: freshChapterID, body: "one two three four five", expectedRevision: 0)
        let afterWriting = try await store.load()
        XCTAssertEqual(afterWriting.progress[novelID], 5)
        XCTAssertEqual(afterWriting.chapterProgress[freshChapterID], 5)
    }

    func testDeletingOlderChapterPreservesWordsWrittenTodayInOtherChapters() async throws {
        let imported = ImportedDocument(
            sourceName: "OldDraft.md", chapterTitle: "Old Draft",
            body: String(repeating: "word ", count: 1000),
            format: .markdown)
        let novelID = try await store.createNovel(title: "Novel", document: imported, timeZone: "UTC")
        let initial = try await store.load()
        let act = try XCTUnwrap(initial.acts.first)
        let importedChapter = try XCTUnwrap(initial.chapters.first)
        let newChapterID = try await store.addChapter(actID: act.id)

        _ = try await store.save(
            chapterID: newChapterID, body: "For the first time in one thousand years", expectedRevision: 0)
        try await store.delete(.chapters, id: importedChapter.id)

        let reopened = try await LibraryStore(url: store.url).load()
        XCTAssertEqual(reopened.progress[novelID], 8)
        XCTAssertEqual(reopened.chapterProgress[newChapterID], 8)
    }

    func testMigratingV1LibraryRecoversTodaysWordsAndRestoresV1Backups() async throws {
        let v1URL = temporaryDirectory.appendingPathComponent("legacy-v1.sqlite")
        let v1BackupCopy = temporaryDirectory.appendingPathComponent("legacy-v1-backup.sqlite")
        let instant = ISO8601DateFormatter().date(from: "2027-01-01T18:00:00Z")!
        let timestamp = instant.timeIntervalSince1970
        let novelID = "novel-1"
        let actID = "act-1"
        let chapterID = "chapter-1"
        let zeroedNovelID = "novel-2"
        let zeroedActID = "act-2"
        let zeroedChapterID = "chapter-2"
        let body = "one two three four five six"

        do {
            let connection = try Database(url: v1URL)
            try connection.transaction {
                for statement in LibraryStore.v1Schema { try connection.execute(statement) }
                try connection.execute(
                    "INSERT INTO novels VALUES (?,?, 'en', 'UTC', ?, ?)",
                    [.text(novelID), .text("Negative Legacy"), .real(timestamp), .real(timestamp)])
                try connection.execute(
                    "INSERT INTO acts VALUES (?, ?, 'Act 1', 0, ?, ?)",
                    [.text(actID), .text(novelID), .real(timestamp), .real(timestamp)])
                try connection.execute(
                    "INSERT INTO chapters VALUES (?, ?, 'Chapter 1', 0, ?, 1, 6, ?, ?, ?)",
                    [
                        .text(chapterID), .text(actID), .text(body), .integer(WordCounter.version),
                        .real(timestamp), .real(timestamp),
                    ])
                try connection.execute(
                    "INSERT INTO progress VALUES (?, '2027-01-01', 'UTC', -16805)", [.text(novelID)])

                try connection.execute(
                    "INSERT INTO novels VALUES (?,?, 'en', 'UTC', ?, ?)",
                    [.text(zeroedNovelID), .text("Zeroed Legacy"), .real(timestamp), .real(timestamp)])
                try connection.execute(
                    "INSERT INTO acts VALUES (?, ?, 'Act 1', 0, ?, ?)",
                    [.text(zeroedActID), .text(zeroedNovelID), .real(timestamp), .real(timestamp)])
                try connection.execute(
                    "INSERT INTO chapters VALUES (?, ?, 'Chapter 1', 0, ?, 2, 6, ?, ?, ?)",
                    [
                        .text(zeroedChapterID), .text(zeroedActID), .text(body),
                        .integer(WordCounter.version), .real(timestamp), .real(timestamp),
                    ])
                try connection.execute(
                    "INSERT INTO progress VALUES (?, '2027-01-01', 'UTC', 0)", [.text(zeroedNovelID)])
                try connection.execute("PRAGMA user_version = 1")
            }
            try connection.backup(to: v1BackupCopy)
        }

        let migratedStore = LibraryStore(url: v1URL)
        let migrated = try await migratedStore.load(now: instant)
        XCTAssertEqual(migrated.progress[novelID], 6)
        XCTAssertEqual(migrated.chapterProgress[chapterID], 6)
        XCTAssertEqual(migrated.progress[zeroedNovelID], 6)
        XCTAssertEqual(migrated.chapterProgress[zeroedChapterID], 6)
        let version = try await migratedStore.perform { try $0.scalar("PRAGMA user_version") }
        XCTAssertEqual(version, LibraryStore.schemaVersion)
        let files = try FileManager.default.contentsOfDirectory(
            at: temporaryDirectory, includingPropertiesForKeys: nil)
        XCTAssertTrue(files.contains { $0.lastPathComponent.hasPrefix("before-migration-") })

        // Restoring an older valid v1 backup into a v2 store migrates it cleanly to v2.
        try await store.restore(from: v1BackupCopy)
        let restored = try await store.load(now: instant)
        XCTAssertEqual(restored.progress[novelID], 6)
        XCTAssertEqual(restored.chapterProgress[chapterID], 6)
        XCTAssertEqual(restored.progress[zeroedNovelID], 6)
        XCTAssertEqual(restored.chapterProgress[zeroedChapterID], 6)
    }

    func testBackupRestoreAndCorruptionRejection() async throws {
        _ = try await store.createNovel(title: "Original")
        let chapter = try await store.load().chapters[0]
        _ = try await store.save(chapterID: chapter.id, body: "saved prose", expectedRevision: 0)
        let backup = temporaryDirectory.appendingPathComponent("backup.sqlite")
        try await store.backup(to: backup)
        _ = try await store.save(chapterID: chapter.id, body: "new prose", expectedRevision: 1)
        try await store.restore(from: backup)
        var document = try await store.loadChapter(id: chapter.id)
        XCTAssertEqual(document.body, "saved prose")
        let bad = temporaryDirectory.appendingPathComponent("bad.sqlite")
        try Data("not a database".utf8).write(to: bad)
        do {
            try await store.restore(from: bad)
            XCTFail()
        } catch {}
        document = try await store.loadChapter(id: chapter.id)
        XCTAssertEqual(document.body, "saved prose")
        let files = try FileManager.default.contentsOfDirectory(
            at: temporaryDirectory, includingPropertiesForKeys: nil)
        XCTAssertTrue(files.contains { $0.lastPathComponent.hasPrefix("before-restore-") })
        for _ in 0..<9 { try await store.automaticBackup() }
        let backups = try FileManager.default.contentsOfDirectory(
            at: temporaryDirectory.appendingPathComponent("Backups"), includingPropertiesForKeys: nil
        ).filter { $0.pathExtension == "sqlite" }
        XCTAssertEqual(backups.count, 7)
    }

    func testMigrationNewerSchemaRollbackAndForeignKeys() async throws {
        _ = try await store.load()
        do {
            try await store.perform { connection in
                try connection.transaction {
                    try connection.execute("INSERT INTO novels VALUES ('rollback','Test','en','UTC',0,0)")
                    try connection.execute("INSERT INTO acts VALUES ('a','missing','Broken',0,0,0)")
                }
            }
            XCTFail()
        } catch {}
        let state = try await store.load()
        XCTAssertTrue(state.novels.isEmpty)
        let newer = temporaryDirectory.appendingPathComponent("newer.sqlite")
        do {
            let connection = try Database(url: newer)
            try connection.execute("PRAGMA user_version = 99")
        }
        do {
            _ = try await LibraryStore(url: newer).load()
            XCTFail()
        } catch { XCTAssertTrue(error.localizedDescription.contains("newer")) }
    }

    func testGoalProgressTimeZoneChangeAndRecount() async throws {
        let id = try await store.createNovel(title: "N", timeZone: "America/Los_Angeles")
        let chapter = try await store.load().chapters[0]
        let instant = ISO8601DateFormatter().date(from: "2026-09-14T00:30:00Z")!
        _ = try await store.save(chapterID: chapter.id, body: "one two", expectedRevision: 0, now: instant)
        try await store.setGoal(
            novelID: id, goal: .init(target: 10, deadline: "2026-09-20"), timeZone: "Asia/Tokyo")
        _ = try await store.save(
            chapterID: chapter.id, body: "one two three", expectedRevision: 1, now: instant)
        let rows = try await store.perform { try $0.query("SELECT * FROM progress ORDER BY date") }
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0]["date"], "2026-09-13")
        XCTAssertEqual(rows[0]["delta"], "2")
        XCTAssertEqual(rows[1]["date"], "2026-09-14")
        XCTAssertEqual(rows[1]["delta"], "1")
        let reopened = try await LibraryStore(url: store.url).load(now: instant)
        XCTAssertEqual(reopened.goals[id]?.target, 10)
        XCTAssertEqual(reopened.progress[id], 1)
    }

    func testTwoHundredThousandWordJourney() async throws {
        let novelID = try await store.createNovel(title: "Large novel", timeZone: "UTC")
        let state = try await store.load()
        let act = state.acts[0]
        let body = String(repeating: "The river carried the light.\n", count: 10000)
        var ids = [state.chapters[0].id]
        for _ in 0..<3 { ids.append(try await store.addChapter(actID: act.id)) }
        for id in ids { _ = try await store.save(chapterID: id, body: body, expectedRevision: 0) }
        // A repeatable extended revision sequence checks accumulated progress and stale ownership.
        for revision in 1...100 {
            let text = body + (revision % 2 == 0 ? "" : "Another word.")
            _ = try await store.save(chapterID: ids[0], body: text, expectedRevision: revision)
        }
        let reopened = try await LibraryStore(url: store.url).load()
        XCTAssertEqual(reopened.chapters.reduce(0) { $0 + $1.wordCount }, 200000)
        XCTAssertEqual(reopened.progress[novelID], 200000)
        XCTAssertEqual(reopened.chapters.first { $0.id == ids[0] }?.revision, 101)
        let text = try await store.exportNovel(id: novelID)
        XCTAssertEqual(text.components(separatedBy: body).count - 1, 4)
    }

    func testDiskFullRollsBackBodyCountAndProgress() async throws {
        let novelID = try await store.createNovel(title: "N")
        let chapter = try await store.load().chapters[0]
        _ = try await store.save(chapterID: chapter.id, body: "safe text", expectedRevision: 0)
        try await store.perform { connection in
            let pages = try connection.scalar("PRAGMA page_count")
            try connection.execute("PRAGMA max_page_count = \(pages)")
        }
        do {
            _ = try await store.save(
                chapterID: chapter.id, body: String(repeating: "words ", count: 100000), expectedRevision: 1)
            XCTFail("Expected SQLITE_FULL")
        } catch { XCTAssertTrue(error.localizedDescription.contains("full")) }
        let state = try await store.load()
        let document = try await store.loadChapter(id: chapter.id)
        XCTAssertEqual(document.body, "safe text")
        XCTAssertEqual(state.chapters[0].revision, 1)
        XCTAssertEqual(state.chapters[0].wordCount, 2)
        XCTAssertEqual(state.progress[novelID], 2)
    }

    func testOrderedExportPreservesBodies() async throws {
        let id = try await store.createNovel(title: "Book")
        var state = try await store.load()
        let body = "\r\n cafe\u{301}\n\n"
        _ = try await store.save(chapterID: state.chapters[0].id, body: body, expectedRevision: 0)
        let other = try await store.createNovel(title: "Unrelated novel")
        state = try await store.load()
        let otherAct = try XCTUnwrap(state.acts.first { $0.novelID == other })
        let otherChapter = try XCTUnwrap(state.chapters.first { $0.actID == otherAct.id })
        _ = try await store.save(chapterID: otherChapter.id, body: "Do not export this", expectedRevision: 0)
        let exported = try await store.exportNovel(id: id)
        XCTAssertEqual(
            Array(exported.utf8),
            Array(("Book\n\nAct 1\n\nChapter 1\n\n" + body + "\n\nAct 2\n\nAct 3").utf8))
    }

    func testSummaryRefreshDoesNotReadChapterBodies() async throws {
        _ = try await store.createNovel(title: "N")
        let chapter = try await store.load().chapters[0]
        _ = try await store.save(chapterID: chapter.id, body: "one two three", expectedRevision: 0)
        // Deliberately make the body column unavailable after opening the store.
        // A metadata read must still work; a document read must report the missing body.
        try await store.perform {
            try $0.execute("ALTER TABLE chapters RENAME COLUMN body TO unavailable_body")
        }
        let library = try await store.load()
        XCTAssertEqual(library.chapters[0].wordCount, 3)
        do {
            _ = try await store.loadChapter(id: chapter.id)
            XCTFail("Document reads require a body")
        } catch { XCTAssertTrue(error.localizedDescription.contains("body")) }
    }

    func testRestoreRejectsMalformedRecordsAndPreservesLiveLibrary() async throws {
        let id = try await store.createNovel(title: "Safe", timeZone: "UTC")
        let chapter = try await store.load().chapters[0]
        _ = try await store.save(chapterID: chapter.id, body: "one two three", expectedRevision: 0)
        for sql in [
            "UPDATE progress SET delta = 'invalid'",
            "UPDATE progress SET date = '2026-02-30'",
            "UPDATE progress SET time_zone = 'invalid-zone'",
            "UPDATE acts SET position = 'invalid' WHERE id = (SELECT id FROM acts LIMIT 1)",
            "UPDATE chapters SET revision = 'invalid'",
            "UPDATE novels SET updated = 'invalid'",
        ] {
            let backup = temporaryDirectory.appendingPathComponent("candidate-\(UUID().uuidString).sqlite")
            try await store.backup(to: backup)
            do {
                let connection = try Database(url: backup)
                try connection.execute(sql)
                try connection.close()
            }
            do {
                try await store.restore(from: backup)
                XCTFail("Must reject: \(sql)")
            } catch { XCTAssertTrue(error is StorageError) }
            let library = try await store.load()
            XCTAssertEqual(library.progress[id], 3)
            let document = try await store.loadChapter(id: chapter.id)
            XCTAssertEqual(document.body, "one two three")
        }
    }

    func testNormalReadsAndSavesRejectMalformedProgress() async throws {
        _ = try await store.createNovel(title: "N")
        let chapter = try await store.load().chapters[0]
        _ = try await store.save(chapterID: chapter.id, body: "one two", expectedRevision: 0)
        try await store.perform { try $0.execute("UPDATE progress SET delta = 'invalid'") }
        do {
            _ = try await store.load()
            XCTFail("Must not silently report zero")
        } catch { XCTAssertTrue(error.localizedDescription.contains("delta")) }
        do {
            _ = try await store.save(chapterID: chapter.id, body: "one two three", expectedRevision: 1)
            XCTFail("Must not add to invalid progress")
        } catch { XCTAssertTrue(error.localizedDescription.contains("delta")) }
        let document = try await store.loadChapter(id: chapter.id)
        XCTAssertEqual(document.body, "one two")
        XCTAssertEqual(document.revision, 1)
    }

    func testFailedBackupsDoNotPublishOrEvictHealthyCopies() async throws {
        _ = try await store.createNovel(title: "N")
        for _ in 0..<7 { try await store.automaticBackup() }
        let backupFolder = temporaryDirectory.appendingPathComponent("Backups")
        let originals = Set(
            try FileManager.default.contentsOfDirectory(at: backupFolder, includingPropertiesForKeys: nil))
        XCTAssertEqual(originals.count, 7)
        // Force verification failure after SQLite has written the staged copy.
        try await store.perform { connection in
            try connection.execute("PRAGMA foreign_keys = OFF")
            try connection.execute("INSERT INTO acts VALUES ('orphan','missing','Bad',0,0,0)")
        }
        for _ in 0..<7 {
            do {
                try await store.automaticBackup()
                XCTFail("Expected failed backup verification")
            } catch { XCTAssertTrue(error.localizedDescription.contains("integrity")) }
        }
        let afterFailures = Set(
            try FileManager.default.contentsOfDirectory(at: backupFolder, includingPropertiesForKeys: nil))
        XCTAssertEqual(
            afterFailures, originals, "Failures must leave neither published files nor staging debris")
        try await store.perform { connection in
            try connection.execute("DELETE FROM acts WHERE id = 'orphan'")
            try connection.execute("PRAGMA foreign_keys = ON")
        }
        try await store.automaticBackup()
        let remaining = Set(
            try FileManager.default.contentsOfDirectory(at: backupFolder, includingPropertiesForKeys: nil))
        XCTAssertEqual(remaining.count, 7)
        XCTAssertEqual(originals.intersection(remaining).count, 6)
        for file in remaining { try LibraryStore.validateLibrary(Database(url: file, readOnly: true)) }
    }

    func testScalarRequiresOneValidInteger() async throws {
        try await store.perform { connection in
            for sql in [
                "SELECT 'invalid'", "SELECT NULL", "SELECT 1 WHERE 0", "SELECT 1, 2",
                "SELECT 1 UNION ALL SELECT 2",
            ] {
                XCTAssertThrowsError(try connection.scalar(sql), sql)
            }
            XCTAssertEqual(try connection.scalar("SELECT COALESCE(SUM(delta), 0) FROM progress"), 0)
        }
    }
}
