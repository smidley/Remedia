// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// A two-line caption below the poster's focus frame. It does not use TVPosterView.caption,
/// which reserves space inside the image and crops a 2:3 poster. No extra focus stop.
@MainActor
final class RemediaRelatedCaption: UILabel {
    static let height: CGFloat = 64
    static let identifier = "remedia.related.reason"

    static func place(in content: UIView, reason: RemediaRelatedReason?) {
        let previous = content.subviews.first { $0 is RemediaRelatedCaption }
        guard let reason else {
            previous?.removeFromSuperview()
            return
        }
        let label = previous as? RemediaRelatedCaption ?? RemediaRelatedCaption()
        label.text = reason.text
        guard label.superview == nil else { return }
        content.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -10),
            label.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            label.heightAnchor.constraint(equalToConstant: height - 8)
        ])
    }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        accessibilityIdentifier = Self.identifier
        isAccessibilityElement = false   // The poster reads the title and full reason together.
        isUserInteractionEnabled = false
        font = .systemFont(ofSize: 22, weight: .regular)
        textColor = UIColor.white.withAlphaComponent(0.75)
        textAlignment = .center
        numberOfLines = 2
        lineBreakMode = .byTruncatingTail
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("RemediaRelatedCaption is not Storyboard-backed") }
}
