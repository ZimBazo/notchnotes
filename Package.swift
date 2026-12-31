// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NotchNotes",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "NotesCore", targets: ["NotesCore"]),
        .executable(name: "NotchNotes", targets: ["NotchNotes"])
    ],
    targets: [
        .target(name: "NotesCore"),
        .target(name: "NotesEditor", dependencies: ["NotesCore"]),
        .executableTarget(name: "NotchNotes", dependencies: ["NotesCore", "NotesEditor"]),
        .testTarget(name: "NotesCoreTests", dependencies: ["NotesCore"]),
        .testTarget(name: "NotesEditorTests", dependencies: ["NotesEditor", "NotesCore"]),
        .testTarget(name: "NotchNotesTests", dependencies: ["NotchNotes"])
    ],
    swiftLanguageVersions: [.v5]
)
