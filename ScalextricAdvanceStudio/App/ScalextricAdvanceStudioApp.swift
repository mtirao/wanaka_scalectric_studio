import SwiftUI
import UniformTypeIdentifiers
import TrackEngine

struct TrackLayoutDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

@main
struct ScalextricAdvanceStudioApp: App {
    @State private var store = StudioStore()

    var body: some Scene {
        WindowGroup("Scalextric Advance Studio") {
            ContentView(store: store)
        }
        #if os(macOS)
        .defaultSize(width: 1320, height: 840)
        #endif
        .commands {
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") { store.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!store.canUndo)

                Button("Redo") { store.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!store.canRedo)
            }

            CommandMenu("Track") {
                Button("Flip Curve / Lane Direction") {
                    if store.selectedPieceID != nil {
                        store.flipSelectedPiece()
                    } else {
                        store.flipNewPieces.toggle()
                    }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("Remove Last Piece") {
                    store.removeLastPiece()
                }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(store.layout.pieces.isEmpty)

                Divider()

                Button("3D Studio View") { store.viewMode = .studio3D }
                    .keyboardShortcut("1", modifiers: .command)
                Button("2D Blueprint View") { store.viewMode = .blueprint2D }
                    .keyboardShortcut("2", modifiers: .command)
                Button("AR Room Preview") { store.viewMode = .arRoom }
                    .keyboardShortcut("3", modifiers: .command)

                Divider()

                Button(store.isSimulatingCars ? "Pause Slot Cars" : "Race Slot Cars") {
                    store.isSimulatingCars.toggle()
                }
                .keyboardShortcut(.space, modifiers: .command)
            }
        }
    }
}
