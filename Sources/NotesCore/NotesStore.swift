import Combine
import Foundation

@MainActor
public final class NotesStore: ObservableObject {
    @Published public private(set) var notes: [Note]
    @Published public private(set) var selectedNoteID: UUID
    @Published public private(set) var errorMessage: String?

    public let fileURL: URL
    private var failedToLoad = false

    public static var defaultFileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("NotchNotes", isDirectory: true)
            .appendingPathComponent("notes.json")
    }

    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultFileURL
        notes = [.scratchpad()]
        selectedNoteID = Note.scratchpadID

        guard FileManager.default.fileExists(atPath: self.fileURL.path) else { return }
        do {
            let data = try Data(contentsOf: self.fileURL)
            let state = try JSONDecoder().decode(DiskState.self, from: data)
            try state.validate()
            notes = Self.ordered(state.notes)
            selectedNoteID = state.selectedNoteID
        } catch {
            failedToLoad = true
            errorMessage = "Не удалось прочитать заметки. Исходный файл сохранён без изменений: \(self.fileURL.path). \(error.localizedDescription)"
        }
    }

    public var selectedNote: Note {
        notes.first(where: { $0.id == selectedNoteID }) ?? scratchpad
    }

    public var scratchpad: Note {
        // All mutations preserve this note, and disk state is validated before use.
        notes.first(where: \.isScratchpad)!
    }

    public var additionalNotes: [Note] {
        notes.filter { !$0.isScratchpad }
    }

    public var canWriteToDisk: Bool { !failedToLoad }

    @discardableResult
    public func createNote() -> UUID {
        let note = Note()
        let insertionIndex = notes.firstIndex { !$0.isScratchpad && !$0.isPinned } ?? notes.endIndex
        notes.insert(note, at: insertionIndex)
        selectedNoteID = note.id
        persistChanges()
        return note.id
    }

    public func selectNote(_ id: UUID) {
        guard selectedNoteID != id, notes.contains(where: { $0.id == id }) else { return }
        selectedNoteID = id
        persistChanges()
    }

    public func updateSelectedBody(_ body: String) {
        updateBody(body, for: selectedNoteID)
    }

    public func updateBody(_ body: String, for id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }), notes[index].body != body else { return }
        notes[index].body = body
        notes[index].updatedAt = Date()
        persistChanges()
    }

    public func deleteNote(_ id: UUID) {
        guard id != Note.scratchpadID, let index = notes.firstIndex(where: { $0.id == id }),
              !notes[index].isScratchpad else { return }
        notes.remove(at: index)
        if selectedNoteID == id { selectedNoteID = Note.scratchpadID }
        persistChanges()
    }

    public func togglePin(_ id: UUID) {
        guard id != Note.scratchpadID, let index = notes.firstIndex(where: { $0.id == id }),
              !notes[index].isScratchpad else { return }
        var updatedNotes = notes
        updatedNotes[index].isPinned.toggle()
        notes = Self.ordered(updatedNotes)
        persistChanges()
    }

    public func save() throws {
        guard !failedToLoad else { throw StoreError.originalFileUnreadable }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let state = DiskState(version: 1, notes: notes, selectedNoteID: selectedNoteID)
            let data = try encoder.encode(state)
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: .atomic)
            errorMessage = nil
        } catch {
            errorMessage = "Не удалось сохранить заметки: \(error.localizedDescription)"
            throw error
        }
    }

    private static func ordered(_ notes: [Note]) -> [Note] {
        notes.filter(\.isScratchpad)
            + notes.filter { !$0.isScratchpad && $0.isPinned }
            + notes.filter { !$0.isScratchpad && !$0.isPinned }
    }

    private func persistChanges() {
        // A failed load must never replace the user's original file with an empty store.
        guard !failedToLoad else { return }
        do { try save() } catch { /* save() publishes the error for the interface. */ }
    }
}

private struct DiskState: Codable {
    let version: Int
    let notes: [Note]
    let selectedNoteID: UUID

    func validate() throws {
        guard version == 1 else { throw StoreError.unsupportedVersion(version) }
        let scratchpads = notes.filter(\.isScratchpad)
        guard scratchpads.count == 1, scratchpads.first?.id == Note.scratchpadID,
              Set(notes.map(\.id)).count == notes.count,
              notes.contains(where: { $0.id == selectedNoteID }) else {
            throw StoreError.invalidContents
        }
    }
}

private enum StoreError: LocalizedError {
    case unsupportedVersion(Int)
    case invalidContents
    case originalFileUnreadable

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version):
            return "Неизвестная версия файла: \(version)."
        case .invalidContents:
            return "Файл заметок содержит некорректные данные."
        case .originalFileUnreadable:
            return "Сохранение отключено, чтобы не перезаписать исходный файл заметок."
        }
    }
}
