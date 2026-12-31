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

    func testVersionOneWithoutPinFieldLoadsWithOriginalIdentityAndDates() throws {
        let fileURL = try temporaryFile()
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let noteID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let original = Data("""
        {"version":1,"notes":[
          {"id":"00000000-0000-0000-0000-000000000002","body":"Старая заметка","createdAt":123,"updatedAt":456,"isScratchpad":false},
          {"id":"00000000-0000-0000-0000-000000000001","body":"Блокнот","createdAt":12,"updatedAt":34,"isScratchpad":true}
        ],"selectedNoteID":"00000000-0000-0000-0000-000000000002"}
        """.utf8)
        try original.write(to: fileURL)

        let store = NotesStore(fileURL: fileURL)
        XCTAssertNil(store.errorMessage)
        XCTAssertTrue(store.canWriteToDisk)
        XCTAssertEqual(store.notes.map(\.id), [Note.scratchpadID, noteID])
        XCTAssertTrue(store.notes.allSatisfy { !$0.isPinned })
        XCTAssertEqual(store.selectedNoteID, noteID)
        XCTAssertEqual(store.selectedNote.body, "Старая заметка")
        XCTAssertEqual(store.selectedNote.createdAt, Date(timeIntervalSinceReferenceDate: 123))
        XCTAssertEqual(store.selectedNote.updatedAt, Date(timeIntervalSinceReferenceDate: 456))
        XCTAssertEqual(try Data(contentsOf: fileURL), original)

        try store.save()
        XCTAssertEqual(NotesStore(fileURL: fileURL).notes, store.notes)
    }

    func testPinRoundTripPreservesSelectionBodyAndEditDate() throws {
        let fileURL = try temporaryFile()
        let store = NotesStore(fileURL: fileURL)
        let noteID = store.createNote()
        store.updateSelectedBody("# Закрепить\nТекст без изменений")
        let original = store.selectedNote
        let selectedID = store.createNote()

        store.togglePin(noteID)
        let pinned = try XCTUnwrap(store.notes.first { $0.id == noteID })
        XCTAssertTrue(pinned.isPinned)
        XCTAssertEqual(pinned.body, original.body)
        XCTAssertEqual(pinned.createdAt, original.createdAt)
        XCTAssertEqual(pinned.updatedAt, original.updatedAt)
        XCTAssertEqual(store.selectedNoteID, selectedID)

        let reloaded = NotesStore(fileURL: fileURL)
        XCTAssertNil(reloaded.errorMessage)
        XCTAssertEqual(reloaded.notes, store.notes)
        XCTAssertEqual(reloaded.selectedNoteID, selectedID)
        reloaded.togglePin(noteID)
        XCTAssertEqual(reloaded.notes.first { $0.id == noteID }, original)
        XCTAssertEqual(NotesStore(fileURL: fileURL).notes, reloaded.notes)
    }

    func testPinningAndCreationKeepStableGroupsWithScratchpadFirst() throws {
        let fileURL = try temporaryFile()
        let store = NotesStore(fileURL: fileURL)
        let first = store.createNote()
        let second = store.createNote()
        let third = store.createNote()
        XCTAssertEqual(store.notes.map(\.id), [Note.scratchpadID, third, second, first])

        store.togglePin(first)
        XCTAssertEqual(store.notes.map(\.id), [Note.scratchpadID, first, third, second])
        store.togglePin(second)
        XCTAssertEqual(store.notes.map(\.id), [Note.scratchpadID, first, second, third])
        store.togglePin(third)
        store.togglePin(first)
        XCTAssertEqual(store.notes.map(\.id), [Note.scratchpadID, second, third, first])

        let newest = store.createNote()
        XCTAssertEqual(store.notes.map(\.id), [Note.scratchpadID, second, third, newest, first])
        XCTAssertEqual(store.selectedNoteID, newest)
        XCTAssertEqual(NotesStore(fileURL: fileURL).notes, store.notes)
    }

    func testLoadingInterleavedPinsNormalizesGroupsStably() throws {
        let fileURL = try temporaryFile()
        let firstUnpinned = Note(body: "Обычная 1")
        let firstPinned = Note(body: "Закреплённая 1", isPinned: true)
        let secondUnpinned = Note(body: "Обычная 2")
        let secondPinned = Note(body: "Закреплённая 2", isPinned: true)
        let state = StoredNotes(
            notes: [firstUnpinned, firstPinned, .scratchpad(), secondUnpinned, secondPinned],
            selectedNoteID: secondUnpinned.id
        )
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: fileURL)

        let store = NotesStore(fileURL: fileURL)
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(store.notes.map(\.id), [Note.scratchpadID, firstPinned.id, secondPinned.id,
                                               firstUnpinned.id, secondUnpinned.id])
        XCTAssertEqual(store.selectedNoteID, secondUnpinned.id)
        try store.save()
        XCTAssertEqual(NotesStore(fileURL: fileURL).notes, store.notes)
    }

    func testPinningScratchpadOrMissingNoteDoesNotChangeStateOrFile() throws {
        let fileURL = try temporaryFile()
        let store = NotesStore(fileURL: fileURL)
        store.createNote()
        store.updateSelectedBody("Сохранить состояние")
        let originalNotes = store.notes
        let originalSelection = store.selectedNoteID
        let originalData = try Data(contentsOf: fileURL)

        store.togglePin(Note.scratchpadID)
        store.togglePin(UUID())
        XCTAssertEqual(store.notes, originalNotes)
        XCTAssertEqual(store.selectedNoteID, originalSelection)
        XCTAssertFalse(store.scratchpad.isPinned)
        XCTAssertEqual(try Data(contentsOf: fileURL), originalData)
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
        let noteID = store.createNote()
        store.togglePin(noteID)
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

private struct StoredNotes: Encodable {
    let version = 1
    let notes: [Note]
    let selectedNoteID: UUID
}
