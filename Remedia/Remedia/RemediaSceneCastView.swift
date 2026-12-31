//
//  "In This Scene": who is on screen, over the paused picture. It takes no focus and no press, and is
//  empty where the server knows no scene cast.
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
    }

    private let row = UIStackView()
    private let scrim = CAGradientLayer()
    private var shown: [SceneCast.Person] = []

    var shownNames: [String] { shown.map(\.name) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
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
        scrim.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 420)
    }

    /// Cheap to call on every clock tick: nothing is rebuilt while the people stay the same.
    func show(_ people: [SceneCast.Person]) {
        let people = Array(people.prefix(Metrics.most))
        guard people != shown else { return }
        shown = people
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        people.forEach { row.addArrangedSubview(Self.column(for: $0)) }
        isHidden = people.isEmpty
    }

    private static func column(for person: SceneCast.Person) -> UIView {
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
        NSLayoutConstraint.activate([
            face.widthAnchor.constraint(equalToConstant: Metrics.face),
            face.heightAnchor.constraint(equalToConstant: Metrics.face),
            column.widthAnchor.constraint(equalToConstant: Metrics.column),
        ])
        return column
    }
}
