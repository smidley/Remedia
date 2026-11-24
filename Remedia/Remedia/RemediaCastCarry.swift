// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import UIKit

/// The way between a person's round photo in a row of people and that person's page. The page
/// dissolves in over the row while a copy of the photo, as it is held in focus, goes from its place in
/// the row to the portrait's place in the page's header. On Back the page dissolves away while the copy
/// comes back to the photo's place, as it then stands in the row. The photo in the row and the portrait
/// in the header do not show while their copy is on its way, so that one photo is seen to move.
///
/// What was carried in is what is carried back. A person whose photo had not come when they were
/// selected, or who has none, is carried neither way; nor is a photo the row no longer shows, or one
/// whose portrait is off the page's screen. Then the page dissolves, and no more. With Reduce Motion on
/// nothing moves: the page is there, and gone.
///
/// A person's page is handed this as its transitioning delegate once it is made, in place of its own
/// blur-fade (`open`), so no line of the page's own file knows of it. The page itself keeps it, until
/// its way back or for as long as the page lives (`key`): a page holds its delegate weakly.
///
/// Back, right after Select. UIKit hands the app no press while a page is on its way in, and for some
/// tens of milliseconds after that focus is not yet inside the page (both measured for the Time
/// Machine's film page on tvOS 27.2's simulator: `RemediaTimeCarry`). A Back pressed then is offered to
/// the app, and the person's page cannot take it. By reading, it would go to the page underneath, and a
/// film's page would slide back to its top under the open person's page. So the carry is asked first
/// (`handleMenuBack`, through `MenuPressInterceptor`), and closes the page by the way back.
final class RemediaCastCarry: NSObject, UIViewControllerTransitioningDelegate, UIViewControllerAnimatedTransitioning, MenuBackHandling {
    /// The view in focus, as the focus system of `view` has it. A test says so here: where tvOS has focus in
    /// the moment after a page's way in is not a test's to arrange.
    static var focused: (UIView) -> UIView? = { UIFocusSystem.focusSystem(for: $0)?.focusedItem as? UIView }

    /// What a page keeps its carry under. The page keeps it, and no table does: a switch of profile closes
    /// a page from the window's root, with no way back to tell the carry, and the carry, with its photo,
    /// then goes when its page does.
    private static var key: UInt8 = 0

    private weak var page: UIViewController?
    /// The person's cell in the row, and the photo it showed when the person was selected: nil for a
    /// person whose photo had not come, or who has none.
    private weak var source: CastCell?
    private let photo: UIImage?
    private var presents = true
    /// Whether the page is on its way in or out now.
    private var moving = false

    private init(page: UIViewController, from source: CastCell?) {
        self.page = page
        self.source = source
        photo = source?.remediaPortrait?.image
    }

    /// Opens `page`, a person's page, over `presenter`, carried there from the person in focus in a row of people.
    static func open(_ page: UIViewController, over presenter: UIViewController) {
        guard presenter.presentedViewController == nil else { return }
        let carry = RemediaCastCarry(page: page, from: focused(presenter.view).flatMap { first(CastCell.self, in: $0) })
        objc_setAssociatedObject(page, &key, carry, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        page.transitioningDelegate = carry
        MenuPressInterceptor.register(carry)
        presenter.present(page, animated: !RemediaMotion.isReduced())
    }

    /// Whether a Back is the carry's to take: its page is in front, with nothing of its own over it, and
    /// focus is not inside it. That is the moment after the page's way in, before tvOS has moved focus
    /// into the page, when the page cannot take the press: the page is closed, by the way back, and the
    /// person is in focus again. A Back that comes while the page is on its way in or out is lost, as
    /// UIKit loses one, and the page settles first. With focus inside the page, or with a film's page, a
    /// biography or a player over it, Back is theirs, and nothing is taken here.
    func handleMenuBack() -> Bool {
        guard let page, page.presentingViewController != nil else {
            left()
            return false
        }
        guard page.presentedViewController == nil, page.viewIfLoaded?.window?.isKeyWindow == true,
              Self.focused(page.view)?.isDescendant(of: page.view) != true else { return false }
        if !moving { page.dismiss(animated: true) }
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
        RemediaMotion.isReduced() ? 0 : RemediaMotion.settle
    }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        let container = context.containerView, opens = presents
        let sheet = context.view(forKey: opens ? .to : .from)
        if opens, let sheet {
            sheet.frame = container.bounds
            container.addSubview(sheet)
        }
        moving = true
        let end = { [self] in
            moving = false
            // On the way back, before the transition is ended: ending it can let the page go.
            if !opens { left() }
            context.completeTransition(!context.transitionWasCancelled)
        }
        // Asked for with no animation, or with Reduce Motion on: there, or gone.
        guard context.isAnimated, !RemediaMotion.isReduced() else { return end() }
        let flight = carried(in: container, opens: opens)
        if let flight {
            container.addSubview(flight.copy)
            flight.stands.forEach { $0.alpha = 0 }
            if !opens { flight.copy.transform = flight.far }
        }
        sheet?.alpha = opens ? 0 : 1
        // Whatever ends the animation, its end takes the copy away, shows the photo and the portrait again
        // and ends the transition: nothing is left over the page's buttons or over the row.
        RemediaMotion.animate(RemediaMotion.settle, {
            sheet?.alpha = opens ? 1 : 0
            if let flight { flight.copy.transform = opens ? flight.far : .identity }
        }, done: {
            flight?.copy.removeFromSuperview()
            flight?.stands.forEach { $0.alpha = 1 }
            end()
        })
    }

    /// The page has gone: nothing is kept for it, and no Back is taken for it.
    private func left() {
        MenuPressInterceptor.resign(self)
        if let page { objc_setAssociatedObject(page, &Self.key, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    /// What is carried on this way, if anything is: a copy of the photo at its place in the row, how it is
    /// moved and grown to stand on the portrait in the page's header (`far`), and the two that stand at
    /// the ends of the way, which do not show while the copy is between them.
    private func carried(in container: UIView, opens: Bool) -> (copy: UIImageView, far: CGAffineTransform, stands: [UIView])? {
        guard let photo, let shown = source?.remediaPortrait, shown.image === photo, Self.shows(shown),
              let sheet = page?.viewIfLoaded else { return nil }
        // The header is made as the page is first laid out, which on the way in is now.
        sheet.layoutIfNeeded()
        guard let header = Self.first(PersonHeaderCell.self, in: sheet) else { return nil }
        header.layoutIfNeeded()
        let portrait = header.remediaPortrait
        // tvOS draws a photo in focus larger than its view, about its middle, and says how large: its guide,
        // whose frame stands once the view has been laid out with it. On the way in the photo is held in
        // focus, as it was selected. On the way back focus is in the page and the photo rests in the row,
        // unless Back was taken before focus had left it.
        let held = opens || Self.focused(shown).map(shown.isDescendant(of:)) == true
        let guide = shown.focusedFrameGuide
        shown.setNeedsLayout()
        shown.layoutIfNeeded()
        let row = shown.convert(held && !guide.layoutFrame.isEmpty ? guide.layoutFrame : shown.bounds, to: container)
        let stand = portrait.convert(portrait.bounds, to: container)
        guard [row, stand].allSatisfy({ !$0.isEmpty && $0.intersects(container.bounds) }) else { return nil }
        let copy = UIImageView(image: photo)
        copy.frame = row
        let far = CGAffineTransform(translationX: stand.midX - row.midX, y: stand.midY - row.midY)
            .scaledBy(x: stand.width / row.width, y: stand.height / row.height)
        return (copy, far, [shown, portrait])
    }

    /// Whether a view is on a screen with nothing it is in hidden: a collection keeps the cells it is not
    /// using in its hierarchy, hidden, and such a cell still holds the photo it last showed.
    private static func shows(_ view: UIView) -> Bool {
        view.window != nil && !sequence(first: view, next: { $0.superview }).contains { $0.isHidden }
    }

    /// The first view of a type in `view` that is not hidden, nor in a hidden view.
    private static func first<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
        if view.isHidden { return nil }
        if let found = view as? T { return found }
        return view.subviews.lazy.compactMap { first(type, in: $0) }.first
    }
}
