// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// The way between a case on the Time Machine's shelf and its film's page. The page dissolves
/// in over the cabin while a copy of the case, as it is held in focus, grows from the case's place toward
/// the page and fades into it. On Back the page dissolves away while a copy of the case, as it then
/// stands on the shelf, comes back to its place. With no cover picture on the case, or with the case no
/// longer on the shelf's screen, it is the dissolve alone. With Reduce Motion on nothing moves: the page
/// is there, and gone.
///
/// A film's page is handed this as its transitioning delegate once it is made, in place of its own
/// blur-fade (`open`), so no line of the page's own file knows of it. The Time Machine keeps it for as
/// long as the page is open: a page holds its delegate weakly.
///
/// Back, right after Select (measured in a walk on tvOS 27.2's simulator). A Back pressed while the case is
/// on its way is lost: UIKit hands the app no press during the transition, so nothing here can take it,
/// and the page stays open. For some tens of milliseconds after the way in, focus is not yet inside the
/// page: a Back pressed then is offered to the app, the page cannot take it, and left alone tvOS takes
/// it and leaves the app with the page open. That one the Time Machine takes, and closes the page (`takesBack`).
final class RemediaTimeCarry: NSObject, UIViewControllerTransitioningDelegate, UIViewControllerAnimatedTransitioning {
    /// Whether nothing moves. A test says so here: it cannot switch Reduce Motion on.
    static var isStill: () -> Bool = { UIAccessibility.isReduceMotionEnabled }
    /// The view in focus, as the focus system of `view` has it. A test says so here: where tvOS has focus in
    /// the moment after a page's way in is not a test's to arrange.
    static var focused: (UIView) -> UIView? = { UIFocusSystem.focusSystem(for: $0)?.focusedItem as? UIView }

    /// How large the copy of a case is at the far end of its way, and how much of the way from its place
    /// to the middle of the screen it goes.
    /// ponytail: both are guesses that nobody has seen on a screen. Tune them here, by eye.
    private static let growth: CGFloat = 2, reach: CGFloat = 0.5

    /// The case the page was opened from, while the shelf still shows it.
    private let source: () -> RemediaTimeCaseCell?
    private weak var page: UIViewController?
    private var presents = true

    init(from source: @escaping () -> RemediaTimeCaseCell?) { self.source = source }

    /// Opens `page` over the Time Machine, carried there from its case.
    func open(_ page: UIViewController, over screen: UIViewController) {
        self.page = page
        page.transitioningDelegate = self
        screen.present(page, animated: !Self.isStill())
    }

    /// Whether a Back that is offered to the Time Machine is its to take while its film's page is up: the
    /// page is in front, with nothing of its own over it, and focus is not inside it. That is the moment
    /// after the page's way in, before tvOS has moved focus into the page, when nobody else takes the
    /// press. The page is then closed, by the way back, and the case is in focus again. With focus inside
    /// the page, or with a player, a menu or a card over it, Back is theirs, and nothing is taken here.
    func takesBack() -> Bool {
        guard let page, page.presentedViewController == nil, page.viewIfLoaded?.window?.isKeyWindow == true,
              Self.focused(page.view)?.isDescendant(of: page.view) != true else { return false }
        page.dismiss(animated: true)
        return true
    }

    func animationController(forPresented presented: UIViewController, presenting: UIViewController,
                             source: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        presents = true
        return self
    }

    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        presents = false
        return self
    }

    func transitionDuration(using context: UIViewControllerContextTransitioning?) -> TimeInterval {
        Self.isStill() ? 0 : RemediaMotion.timeMachinePageOpen
    }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        let container = context.containerView, opens = presents
        let sheet = context.view(forKey: opens ? .to : .from)
        if opens, let sheet {
            sheet.frame = container.bounds
            container.addSubview(sheet)
        }
        let end = { context.completeTransition(!context.transitionWasCancelled) }
        // Asked for with no animation (the Time Machine leaving), or with Reduce Motion on: there, or gone.
        guard context.isAnimated, !Self.isStill() else { return end() }
        // What is carried is the case as it is seen on the shelf, and only with its cover's picture on it: on
        // the way in as it was held when it was selected, whether or not focus has left it by now, and on the
        // way back as it stands there.
        let copy: UIView? = source().flatMap { shown in
            guard shown.hasCover else { return nil }
            let carried = shown.carried(held: opens || shown.isFocused)
            carried.center = shown.convert(CGPoint(x: shown.bounds.midX, y: shown.bounds.midY), to: container)
            container.addSubview(carried)
            return carried
        }
        let far = copy.map { copy in
            CGAffineTransform(translationX: (container.bounds.midX - copy.center.x) * Self.reach,
                              y: (container.bounds.midY - copy.center.y) * Self.reach)
                .scaledBy(x: Self.growth, y: Self.growth)
        } ?? .identity
        sheet?.alpha = opens ? 0 : 1
        copy?.alpha = opens ? 1 : 0
        copy?.transform = opens ? .identity : far
        // Whatever ends the animation, its end takes the copy away and ends the transition: nothing is
        // left over the page's buttons or over the shelf.
        RemediaMotion.animate(RemediaMotion.timeMachinePageOpen, {
            sheet?.alpha = opens ? 1 : 0
            copy?.alpha = opens ? 0 : 1
            copy?.transform = opens ? far : .identity
        }, done: {
            copy?.removeFromSuperview()
            end()
        })
    }
}
