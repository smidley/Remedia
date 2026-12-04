// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

extension HostPlatform {
    /// UIKit's answers for the shared stores on visionOS; call first thing at launch.
    /// The same set the iPhone app installs: visionOS has the same UIKit application,
    /// accessibility and icon APIs, so no host value keeps its default.
    static func installVision() {
        willEnterForeground = UIApplication.willEnterForegroundNotification
        appearanceChangeNotifications = [
            UIAccessibility.videoAutoplayStatusDidChangeNotification,
            UIAccessibility.reduceMotionStatusDidChangeNotification,
            UIApplication.willResignActiveNotification, UIApplication.didBecomeActiveNotification
        ]
        isForeground = { UIApplication.shared.applicationState == .active }
        allowsVideoPreviews = { UIAccessibility.isVideoAutoplayEnabled && !UIAccessibility.isReduceMotionEnabled }
        alternateIconName = { UIApplication.shared.alternateIconName }
        setAlternateIconName = { UIApplication.shared.setAlternateIconName($0) }
    }
}
