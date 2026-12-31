import Foundation
import XCTest
@testable import NotesCore

@MainActor
final class NotesStoreTests: XCTestCase {
    private func temporaryFile() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NotchNotesTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock {
            if FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.removeItem(at: directory)
            }
        }
        return directory.appendingPathComponent("notes.json")
    }

    func testRoundTripPreservesBodiesSelectionAndNoteIdentity() throws {
        let fileURL = try temporaryFile()
        let store = NotesStore(fileURL: fileURL)
        store.updateSelectedBody("Постоянная мысль")
        let firstID = store.createNote()
        store.updateSelectedBody("Первая заметка\nЕщё строка")
        let secondID = store.createNote()
        store.updateSelectedBody("Вторая заметка")
        store.selectNote(firstID)

        let reloaded = NotesStore(fileURL: fileURL)
        XCTAssertNil(reloaded.errorMessage)
        XCTAssertEqual(reloaded.notes, store.notes)
        XCTAssertEqual(reloaded.selectedNoteID, firstID)
        XCTAssertEqual(reloaded.scratchpad.body, "Постоянная мысль")
        XCTAssertTrue(reloaded.additionalNotes.contains(where: { $0.id == secondID }))
    }

    func testPermanentScratchpadCannotBeDeleted() throws {
        let fileURL = try temporaryFile()
        let store = NotesStore(fileURL: fileURL)
        store.updateSelectedBody("Оставить")
        store.deleteNote(Note.scratchpadID)
        XCTAssertEqual(store.notes.count, 1)
        XCTAssertEqual(store.scratchpad.body, "Оставить")

        let disposableID = store.createNote()
        store.deleteNote(disposableID)
        XCTAssertEqual(store.selectedNoteID, Note.scratchpadID)
        XCTAssertEqual(store.notes.count, 1)
        XCTAssertEqual(NotesStore(fileURL: fileURL).scratchpad.body, "Оставить")
    }

    func testMalformedFileIsNotOverwrittenByEditsOrExplicitSave() throws {
        let fileURL = try temporaryFile()
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = Data("{broken-but-valuable-file".utf8)
        try original.write(to: fileURL)

        let store = NotesStore(fileURL: fileURL)
        XCTAssertNotNil(store.errorMessage)
        XCTAssertFalse(store.canWriteToDisk)
        store.updateSelectedBody("Не перезаписывать файл")
        store.createNote()
        XCTAssertThrowsError(try store.save())
        XCTAssertEqual(try Data(contentsOf: fileURL), original)
    }

    func testInvalidScratchpadDataIsRejectedWithoutReplacingFile() throws {
        let fileURL = try temporaryFile()
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let original = Data("""
        {"version":1,"notes":[],"selectedNoteID":"00000000-0000-0000-0000-000000000001"}
        """.utf8)
        try original.write(to: fileURL)

        let store = NotesStore(fileURL: fileURL)
        XCTAssertNotNil(store.errorMessage)
        store.updateSelectedBody("Черновик")
        XCTAssertEqual(try Data(contentsOf: fileURL), original)
    }

    func testWriteFailureIsVisibleAndKeepsInMemoryNote() throws {
        let fileURL = try temporaryFile()
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let parentFile = fileURL.deletingLastPathComponent().appendingPathComponent("file-instead-of-directory")
        try Data("blocked".utf8).write(to: parentFile)
        let store = NotesStore(fileURL: parentFile.appendingPathComponent("notes.json"))
        store.updateSelectedBody("В памяти")

        XCTAssertEqual(store.scratchpad.body, "В памяти")
        XCTAssertNotNil(store.errorMessage)
        XCTAssertThrowsError(try store.save())

        try FileManager.default.removeItem(at: parentFile)
        try store.save()
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(NotesStore(fileURL: store.fileURL).scratchpad.body, "В памяти")
    }
}
