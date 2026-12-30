import UIKit

/// The list in a UIKit app, used like any other view controller.
final class NotesNavigationController: UINavigationController {
    private let screen = NotesViewController()
    private var notes = Note.samples

    override func viewDidLoad() {
        super.viewDidLoad()
        screen.title = "UIKit"
        screen.navigationItem.rightBarButtonItem = UIBarButtonItem(
            systemItem: .add,
            primaryAction: UIAction { [weak self] _ in self?.addNote() }
        )
        screen.onSelect = { [weak self] note in
            self?.pushViewController(NoteDetailViewController(note: note), animated: true)
        }
        screen.show(notes, animated: false)
        viewControllers = [screen]
    }

    private func addNote() {
        notes.insert(Note(id: UUID(), text: "A new note"), at: 0)
        screen.show(notes, animated: true)
    }
}

final class NoteDetailViewController: UIViewController {
    private let note: Note

    init(note: Note) {
        self.note = note
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let label = UILabel()
        label.text = note.text
        label.numberOfLines = 0
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            label.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor)
        ])
    }
}
