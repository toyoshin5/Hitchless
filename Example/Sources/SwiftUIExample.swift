import SwiftUI

/// The list in a SwiftUI app, wrapped once for SwiftUI.
struct NotesList: UIViewControllerRepresentable {
    let notes: [Note]
    let onSelect: (Note) -> Void

    func makeUIViewController(context: Context) -> NotesViewController {
        NotesViewController()
    }

    func updateUIViewController(_ screen: NotesViewController, context: Context) {
        screen.onSelect = onSelect
        screen.show(notes, animated: context.transaction.animation != nil)
    }
}

struct NotesScreen: View {
    @State private var notes = Note.samples
    @State private var path: [Note.ID] = []

    var body: some View {
        NavigationStack(path: $path) {
            NotesList(notes: notes) { path.append($0.id) }
                .ignoresSafeArea()
                .navigationTitle("SwiftUI")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    Button("Add", systemImage: "plus") {
                        withAnimation { notes.insert(Note(id: UUID(), text: "A new note"), at: 0) }
                    }
                }
                .navigationDestination(for: Note.ID.self) { id in
                    Text(notes.first { $0.id == id }?.text ?? "")
                        .padding()
                }
        }
    }
}
