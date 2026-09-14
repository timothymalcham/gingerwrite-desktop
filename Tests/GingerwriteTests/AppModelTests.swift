import XCTest

@testable import Gingerwrite

@MainActor
final class AppModelTests: XCTestCase {
    private func waitForOperation(_ model: AppModel) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while model.busy, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertFalse(model.busy, "Operation did not finish")
    }

    func testBackupFailureAndSuccessPreserveEditorSession() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(url: folder.appendingPathComponent("Library.sqlite"))
        _ = try await model.store.createNovel(title: "N")
        await model.reloadLibrary()
        let session = model.editor.sessionID
        let chapter = try XCTUnwrap(model.editor.chapter)
        let destination = folder.appendingPathComponent("backup.sqlite")
        try await model.store.backup(to: destination)
        model.withSavedEditor { try await model.store.backup(to: destination) }
        try await waitForOperation(model)
        XCTAssertTrue(model.canEdit)
        XCTAssertEqual(model.editor.sessionID, session)
        XCTAssertEqual(model.editor.chapter, chapter)
        XCTAssertTrue(model.errorMessage?.contains("new backup filename") == true)

        model.editor.edit("new writing")
        let next = folder.appendingPathComponent("next.sqlite")
        model.withSavedEditor { try await model.store.backup(to: next) }
        try await waitForOperation(model)
        XCTAssertTrue(model.canEdit)
        XCTAssertEqual(model.editor.sessionID, session)
        XCTAssertFalse(model.editor.isDirty)
        let backedUp = try await LibraryStore(url: next).loadChapter(id: chapter.id)
        XCTAssertEqual(backedUp.body, "new writing", "Flush must complete before copying")
    }

    func testExportFailureAndCancellationPreserveEditorSession() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(url: folder.appendingPathComponent("Library.sqlite"))
        let novel = try await model.store.createNovel(title: "N")
        await model.reloadLibrary()
        let session = model.editor.sessionID
        model.withSavedEditor {
            let text = try await model.store.exportNovel(id: novel)
            // An existing directory cannot be overwritten with the exported file.
            try text.write(to: folder, atomically: true, encoding: .utf8)
        }
        try await waitForOperation(model)
        XCTAssertNotNil(model.errorMessage)
        XCTAssertTrue(model.canEdit)
        XCTAssertEqual(model.editor.sessionID, session)
        model.withSavedEditor {
            // Save panel cancelled.
        }
        try await waitForOperation(model)
        XCTAssertTrue(model.canEdit)
        XCTAssertEqual(model.editor.sessionID, session)
    }

    func testDeleteRefreshFailureBlocksEditingUntilReconciled() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(url: folder.appendingPathComponent("Library.sqlite"))
        _ = try await model.store.createNovel(title: "Audit")
        await model.reloadLibrary()
        let chapter = try XCTUnwrap(model.editor.chapter)
        // Break reads after initialization without preventing the delete transaction.
        try await model.store.perform { try $0.execute("ALTER TABLE goals RENAME TO unavailable_goals") }
        model.delete(.chapters, id: chapter.id)
        try await waitForOperation(model)
        let count = try await model.store.perform { try $0.scalar("SELECT count(*) FROM chapters") }
        XCTAssertEqual(count, 0)
        XCTAssertFalse(model.canEdit)
        XCTAssertNotNil(model.errorMessage)
        XCTAssertEqual(model.editor.chapter?.id, chapter.id, "Retain the previous buffer for export")
        let session = model.editor.sessionID
        await model.refresh()
        XCTAssertEqual(model.editor.sessionID, session)
        XCTAssertFalse(model.canEdit, "A background refresh must not unlock an unreconciled editor")
        try await model.store.perform { try $0.execute("ALTER TABLE unavailable_goals RENAME TO goals") }
        await model.reloadLibrary()
        XCTAssertTrue(model.canEdit)
        XCTAssertNil(model.editor.chapter)
        XCTAssertTrue(model.library.chapters.isEmpty)
        XCTAssertNil(model.errorMessage)
    }

    func testFailedDocumentLoadPreservesSelectionAndRetriesRequestedChapter() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(url: folder.appendingPathComponent("Library.sqlite"))
        _ = try await model.store.createNovel(title: "Audit")
        await model.reloadLibrary()
        let old = try XCTUnwrap(model.editor.chapter)
        let next = try await model.store.addChapter(actID: old.summary.actID)
        await model.refresh()
        let summary = try XCTUnwrap(model.library.chapters.first { $0.id == next })
        try await model.store.perform {
            try $0.execute("ALTER TABLE chapters RENAME COLUMN body TO unavailable_body")
        }
        model.selectChapter(summary)
        try await waitForOperation(model)
        XCTAssertFalse(model.canEdit)
        XCTAssertEqual(model.editor.chapter?.id, old.id)
        try await model.store.perform {
            try $0.execute("ALTER TABLE chapters RENAME COLUMN unavailable_body TO body")
        }
        await model.reloadLibrary()
        XCTAssertTrue(model.canEdit)
        XCTAssertEqual(model.editor.chapter?.id, next)
    }

    func testCreateAndRenameReconcileWithoutLosingEditorSession() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(url: folder.appendingPathComponent("Library.sqlite"))
        await model.reloadLibrary()
        model.newNovel(title: "First")
        try await waitForOperation(model)
        let chapter = try XCTUnwrap(model.editor.chapter)
        let session = model.editor.sessionID
        model.editor.edit("one two three")
        model.run {
            try await model.store.rename(.chapters, id: chapter.id, title: "Renamed")
            await model.refresh()  // Must not supersede the operation's required snapshot.
            return .current
        }
        try await waitForOperation(model)
        XCTAssertTrue(model.canEdit)
        XCTAssertEqual(model.editor.body, "one two three")
        XCTAssertEqual(model.editor.sessionID, session)
        XCTAssertEqual(model.library.chapters.first?.title, "Renamed")
        XCTAssertEqual(model.total, 3)
        model.addChapter(try XCTUnwrap(model.acts.first))
        try await waitForOperation(model)
        XCTAssertNotEqual(model.editor.chapter?.id, chapter.id)
        XCTAssertEqual(model.library.chapters.count, 2)
        XCTAssertEqual(model.total, 3)
    }

    func testRestoreReopensSameIDAndRevisionWithDifferentText() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(url: folder.appendingPathComponent("Library.sqlite"))
        _ = try await model.store.createNovel(title: "Audit")
        await model.reloadLibrary()
        model.editor.edit("old text")
        let saved = await model.editor.flush()
        XCTAssertTrue(saved)
        let session = model.editor.sessionID
        let backup = folder.appendingPathComponent("backup.sqlite")
        try await model.store.backup(to: backup)
        do {
            let connection = try Database(url: backup)
            try connection.execute("UPDATE chapters SET body = 'new text'")
            try connection.close()
        }
        model.run {
            try await model.store.restore(from: backup)
            return .first
        }
        try await waitForOperation(model)
        XCTAssertTrue(model.canEdit)
        XCTAssertEqual(model.editor.body, "new text")
        XCTAssertNotEqual(model.editor.sessionID, session)
        XCTAssertEqual(model.editor.chapter?.revision, 1)
    }

    func testFailedFlushPreservesEditableBufferAndPreventsMutation() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = AppModel(url: folder.appendingPathComponent("Library.sqlite"))
        _ = try await model.store.createNovel(title: "Audit")
        await model.reloadLibrary()
        let chapter = try XCTUnwrap(model.editor.chapter)
        model.editor.edit("Keep this writing")
        try await model.store.perform { try $0.execute("PRAGMA query_only = ON") }
        model.delete(.chapters, id: chapter.id)
        try await waitForOperation(model)
        XCTAssertTrue(model.canEdit)
        XCTAssertEqual(model.editor.body, "Keep this writing")
        XCTAssertTrue(model.editor.isDirty)
        let count = try await model.store.perform { try $0.scalar("SELECT count(*) FROM chapters") }
        XCTAssertEqual(count, 1)
        try await model.store.perform { try $0.execute("PRAGMA query_only = OFF") }
        let saved = await model.editor.flush()
        XCTAssertTrue(saved)
    }
}
