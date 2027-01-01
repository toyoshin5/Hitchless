import SwiftUI

@main
struct HitchlessExampleApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("SwiftUI", systemImage: "swift") {
                    NotesScreen()
                }
                Tab("UIKit", systemImage: "square.stack") {
                    Screen { NotesNavigationController() }
                        .ignoresSafeArea()
                }
                Tab("Layouts", systemImage: "square.grid.2x2") {
                    Screen { LayoutsViewController() }
                        .ignoresSafeArea()
                }
                Tab("Sticky", systemImage: "pin") {
                    Screen { StickyViewController() }
                        .ignoresSafeArea(edges: .bottom)
                }
            }
        }
    }
}

/// Shows a UIKit example inside this app.
private struct Screen: UIViewControllerRepresentable {
    let make: () -> UIViewController

    func makeUIViewController(context: Context) -> UIViewController { make() }
    func updateUIViewController(_ screen: UIViewController, context: Context) {}
}

extension Note {
    /// 5,000 notes of different lengths.
    static let samples: [Note] = {
        let sentences = [
            "Buy milk and bread on the way home.",
            "The meeting moved to Thursday, so there is time to finish the slides first.",
            "Ideas for the trip: the old lighthouse, the fish market, and the small museum near the station.",
            "Call the dentist.",
            "The new cafe on the corner has good coffee, but it gets crowded after ten."
        ]
        return (0..<5_000).map { index in
            let text = (0...(index * 7 % 4)).map { sentences[(index + $0) % sentences.count] }.joined(separator: " ")
            return Note(id: UUID(), text: "\(index + 1). \(text)")
        }
    }()
}
