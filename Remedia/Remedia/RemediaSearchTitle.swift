// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// A Search result's title with the letters the query matches a step heavier, in the title's
/// own font size and colour (`RemediaSearchEmphasis` says which).
enum RemediaSearchTitle {
    static func text(_ title: String, matching query: String, font: UIFont, color: UIColor) -> NSAttributedString {
        let text = NSMutableAttributedString(string: title, attributes: [.font: font, .foregroundColor: color])
        let heavier = UIFont.systemFont(ofSize: font.pointSize, weight: .heavy)
        for range in RemediaSearchEmphasis.ranges(in: title, query: query) {
            text.addAttribute(.font, value: heavier, range: range)
        }
        return text
    }

    /// Sets `label`'s title in `font`, keeping its colour and line break (so a long title is still cut at its end).
    static func show(_ title: String, matching query: String, in label: UILabel, font: UIFont) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = label.lineBreakMode
        let text = NSMutableAttributedString(attributedString: Self.text(title, matching: query, font: font,
                                                                          color: label.textColor))
        text.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: text.length))
        label.attributedText = text
    }

    /// The stretches of `label`'s text drawn in another font than `base` (tests).
    static func emphasized(in label: UILabel, besides base: UIFont) -> [String] {
        guard let text = label.attributedText else { return [] }
        var out: [String] = []
        text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let font = value as? UIFont, font != base { out.append((text.string as NSString).substring(with: range)) }
        }
        return out
    }
}
