// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import Foundation

/// What the PIN pad does with four digits: the rule (`RemediaProfilePIN`, five wrong tries in a
/// row and then a half-minute wait) is shared; this says what the pad shows and when it takes digits.
@MainActor
struct VisionPINModel {
    enum Judged: Equatable {
        case accepted
        case wrong
        /// The pad takes no PIN for this many seconds.
        case waiting(Int)
    }

    var check: (String) -> Bool
    var wait: () -> TimeInterval?

    init(userID: String) {
        check = { RemediaProfilePIN.check($0, for: userID) }
        wait = { RemediaProfilePIN.wait(for: userID) }
    }

    init(check: @escaping (String) -> Bool, wait: @escaping () -> TimeInterval?) {
        self.check = check
        self.wait = wait
    }

    /// While the pad waits it takes nothing: the digits are not even checked.
    func judge(_ pin: String) -> Judged {
        if let seconds = wait() { return .waiting(Int(seconds.rounded(.up))) }
        if check(pin) { return .accepted }
        if let seconds = wait() { return .waiting(Int(seconds.rounded(.up))) }
        return .wrong
    }

    /// Only digits, four at most.
    static func digits(_ typed: String) -> String {
        String(typed.filter { ("0"..."9").contains($0) }.prefix(4))
    }

    static func message(_ judged: Judged) -> String? {
        switch judged {
        case .accepted: nil
        case .wrong: String(localized: "Wrong PIN. Try again")
        case .waiting(let seconds): String(localized: "Too many tries. Try again in \(seconds) seconds.")
        }
    }
}
