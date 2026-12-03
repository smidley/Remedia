import QuartzCore

/// A display link that holds its owner weakly. `CADisplayLink(target:)` keeps its target until the link is
/// invalidated, so a view whose link was running when it was let go was kept alive, and ticked, until
/// something stopped the link. This link's target holds the owner weakly and ends the link at its first
/// tick after the owner is gone. The link is not added to a run loop: the caller does that, as before.
enum RemediaDisplayLink {
    static func make<Owner: AnyObject>(for owner: Owner,
                                       _ step: @escaping (Owner, CADisplayLink) -> Void) -> CADisplayLink {
        let target = Target { [weak owner] link in
            guard let owner else { link.invalidate(); return }
            step(owner, link)
        }
        return CADisplayLink(target: target, selector: #selector(Target.tick(_:)))
    }

    private final class Target: NSObject {
        let step: (CADisplayLink) -> Void
        init(_ step: @escaping (CADisplayLink) -> Void) { self.step = step }
        @objc func tick(_ link: CADisplayLink) { step(link) }
    }
}
