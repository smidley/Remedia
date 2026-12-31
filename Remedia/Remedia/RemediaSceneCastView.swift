//
//  "In This Scene": who is on screen, over the paused picture. A face takes focus and Select, which opens
//  that person. It is empty where the server knows no scene cast, and covers only the top of the screen:
//  a view over the whole of it would keep focus from the player's anchor.
//

import UIKit

final class RemediaSceneCastView: UIView {

    private enum Metrics {
        static let margin: CGFloat = 80
        static let top: CGFloat = 60
        static let face: CGFloat = 120
        static let column: CGFloat = 200
        static let gap: CGFloat = 24
        static let most = 6
        static let height: CGFloat = 340
    }

    private let row = UIStackView()
    private let scrim = CAGradientLayer()
    private var shown: [SceneCast.Person] = []

    var shownNames: [String] { shown.map(\.name) }
    /// False from the moment the row starts to leave, while it is still fading.
    var isShowing: Bool { !shown.isEmpty }

    /// The row gives way to the backdrop art, and stays gone as the screen dims.
    static func shows(under tier: UniversalPlayerViewModel.PausePresentation) -> Bool {
        tier == .frame || tier == .info
    }
    var faces: [RemediaSceneFace] { row.arrangedSubviews.compactMap { $0 as? RemediaSceneFace } }
    var onSelect: ((SceneCast.Person) -> Void)?
    static var height: CGFloat { Metrics.height }
    private weak var lastFocused: RemediaSceneFace?

    override var preferredFocusEnvironments: [UIFocusEnvironment] {
        if let lastFocused, lastFocused.superview != nil { return [lastFocused] }
        return faces.first(where: \.canBecomeFocused).map { [$0] } ?? []
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if let face = context.nextFocusedView as? RemediaSceneFace, face.isDescendant(of: self) { lastFocused = face }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        scrim.colors = [UIColor(white: 0, alpha: 0.75).cgColor, UIColor.clear.cgColor]
        layer.addSublayer(scrim)

        let caption = UILabel()
        caption.text = String(localized: "In This Scene")
        caption.font = .systemFont(ofSize: 29, weight: .semibold)
        caption.textColor = UIColor(white: 1, alpha: 0.8)

        row.axis = .horizontal
        row.alignment = .top
        row.spacing = Metrics.gap

        let stack = UIStackView(arrangedSubviews: [caption, row])
        stack.axis = .vertical
        stack.alignment = .leading
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: Metrics.top),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Metrics.margin),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrim.frame = bounds
    }

    /// Cheap to call on every clock tick: nothing is rebuilt while the people stay the same.
    func show(_ people: [SceneCast.Person]) {
        let people = Array(people.prefix(Metrics.most))
        guard people != shown else { return }
        shown = people
        isUserInteractionEnabled = isShowing
        guard isShowing else { return fadeOut() }
        removeFaces()
        people.forEach { person in
            let face = Self.column(for: person)
            face.onSelect = { [weak self] in self?.onSelect?(person) }
            row.addArrangedSubview(face)
        }
        if isHidden {
            isHidden = false
            alpha = window == nil ? 1 : 0
        }
        RemediaMotion.animate { self.alpha = 1 }
    }

    /// Fades with the people it had; they go once it is out of sight.
    private func fadeOut() {
        let gone = { [weak self] in
            guard let self, !self.isShowing else { return }
            self.isHidden = true
            self.removeFaces()
        }
        guard window != nil else { return gone() }
        RemediaMotion.animate(RemediaMotion.settle, { self.alpha = 0 }, done: gone)
    }

    private func removeFaces() {
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
    }

    private static func column(for person: SceneCast.Person) -> RemediaSceneFace {
        let face = UIImageView()
        face.contentMode = .scaleAspectFill
        face.backgroundColor = UIColor(white: 1, alpha: 0.12)
        face.layer.cornerRadius = Metrics.face / 2
        face.clipsToBounds = true
        if let url = person.imageURL {
            Task { [weak face] in
                let image = await ImageCacheManager.shared.image(for: url)
                face?.image = image
            }
        }

        func label(_ text: String, size: CGFloat, alpha: CGFloat, weight: UIFont.Weight) -> UILabel {
            let label = UILabel()
            label.text = text
            label.font = .systemFont(ofSize: size, weight: weight)
            label.textColor = UIColor(white: 1, alpha: alpha)
            label.textAlignment = .center
            label.numberOfLines = 2
            return label
        }

        let column = UIStackView(arrangedSubviews: [face, label(person.name, size: 24, alpha: 1, weight: .semibold)])
        if let role = person.role { column.addArrangedSubview(label(role, size: 21, alpha: 0.65, weight: .regular)) }
        column.axis = .vertical
        column.alignment = .center
        column.spacing = 8
        column.translatesAutoresizingMaskIntoConstraints = false

        let cell = RemediaSceneFace(focusable: person.id != nil)
        cell.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: cell.topAnchor),
            column.bottomAnchor.constraint(equalTo: cell.bottomAnchor),
            column.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            face.widthAnchor.constraint(equalToConstant: Metrics.face),
            face.heightAnchor.constraint(equalToConstant: Metrics.face),
            column.widthAnchor.constraint(equalToConstant: Metrics.column),
        ])
        return cell
    }
}

/// One person of the scene: lifts in focus, and Select opens them.
final class RemediaSceneFace: UIView {
    var onSelect: (() -> Void)?
    private let focusable: Bool

    init(focusable: Bool) {
        self.focusable = focusable
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var canBecomeFocused: Bool { focusable }

    func select() { onSelect?() }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        coordinator.addCoordinatedAnimations {
            self.transform = self.isFocused ? CGAffineTransform(scaleX: 1.12, y: 1.12) : .identity
        }
    }

    // Select is this view's own; every other press goes on to the player.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .select }) { return }
        super.pressesBegan(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .select }) { return select() }
        super.pressesEnded(presses, with: event)
    }
}
