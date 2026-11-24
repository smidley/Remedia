// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import UIKit

/// Adding a Jellyfin server starts here. The screen looks for servers on the home network by
/// itself and lists what it finds. Choosing one, or asking to type an address, opens the sign-in
/// form the app already has, with the address filled in. Menu closes the screen, as it does every
/// other: it has no button for going back.
final class RemediaConnectionViewController: UIViewController {
    /// A search: it hands over each server it finds, and returns when it is over.
    typealias Scan = @MainActor (_ found: (RemediaLocalDiscovery.Server) -> Void) async throws -> Void

    var onConnected: (() -> Void)?
    private let scan: Scan
    private let spinner = UIActivityIndicatorView(style: .large)
    private let status = UILabel()
    private let results = UIStackView()
    private let resultsScroll = UIScrollView()
    private let retry = UIButton(configuration: .glass())
    private lazy var typeAddress = button(String(localized: "Enter Server Address Manually")) { [weak self] in self?.manual() }
    private var search: Task<Void, Never>?

    /// `scan` is the search the screen runs. The app's own asks the home network.
    init(scan: @escaping Scan = { try await RemediaLocalDiscovery.scan(found: $0) }) {
        self.scan = scan
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The first server found, since choosing it is what the screen is for. Until there is one,
    /// typing an address.
    override var preferredFocusEnvironments: [UIFocusEnvironment] { [results.arrangedSubviews.first ?? typeAddress] }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.035, green: 0.065, blue: 0.12, alpha: 1)
        let title = UILabel()
        title.text = String(localized: "Connect Your Jellyfin Server")
        title.font = .systemFont(ofSize: 48, weight: .bold)
        status.font = .systemFont(ofSize: 26)
        status.numberOfLines = 2; status.textAlignment = .center
        spinner.hidesWhenStopped = true
        spinner.accessibilityLabel = String(localized: "Searching for local Jellyfin servers")
        let searching = UIStackView(arrangedSubviews: [spinner, status])
        searching.spacing = 18; searching.alignment = .center
        // The spinner is taller than the words beside it: the line keeps its height when it stops.
        searching.heightAnchor.constraint(greaterThanOrEqualToConstant: spinner.intrinsicContentSize.height).isActive = true
        results.axis = .vertical; results.spacing = 14; results.alignment = .fill
        resultsScroll.translatesAutoresizingMaskIntoConstraints = false
        results.translatesAutoresizingMaskIntoConstraints = false
        resultsScroll.addSubview(results)
        // A server in focus is drawn larger, and the list cuts off what leaves it: so the servers
        // keep this far from its edges.
        let room: CGFloat = 8
        NSLayoutConstraint.activate([
            resultsScroll.heightAnchor.constraint(equalToConstant: 260),
            resultsScroll.widthAnchor.constraint(equalToConstant: 1000),
            results.topAnchor.constraint(equalTo: resultsScroll.contentLayoutGuide.topAnchor, constant: room),
            results.bottomAnchor.constraint(equalTo: resultsScroll.contentLayoutGuide.bottomAnchor, constant: -room),
            results.leadingAnchor.constraint(equalTo: resultsScroll.contentLayoutGuide.leadingAnchor, constant: room),
            results.trailingAnchor.constraint(equalTo: resultsScroll.contentLayoutGuide.trailingAnchor, constant: -room),
            results.widthAnchor.constraint(equalTo: resultsScroll.frameLayoutGuide.widthAnchor, constant: -2 * room)
        ])
        retry.configuration?.title = String(localized: "Search Again")
        retry.addAction(UIAction { [weak self] _ in self?.startSearch() }, for: .primaryActionTriggered)
        let stack = UIStackView(arrangedSubviews: [title, searching, resultsScroll, retry, typeAddress])
        stack.axis = .vertical; stack.alignment = .center; stack.spacing = 24
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        // The screen grows downwards from its title, which stands where the first screen's does:
        // a server found, or Search Again appearing, moves nothing above it.
        NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: view.centerXAnchor), stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 236), stack.widthAnchor.constraint(lessThanOrEqualToConstant: 1250)])
        NotificationCenter.default.addObserver(self, selector: #selector(backgrounded), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(foregrounded), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); startSearch() }
    override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); stopSearch() }
    @objc private func backgrounded() { stopSearch(); status.text = String(localized: "Search paused") }
    @objc private func foregrounded() { if viewIfLoaded?.window != nil, presentedViewController == nil { startSearch() } }

    private func stopSearch() { search?.cancel(); search = nil; spinner.stopAnimating() }
    private func startSearch() {
        stopSearch()
        results.arrangedSubviews.forEach { $0.removeFromSuperview() }
        resultsScroll.isHidden = true
        status.text = String(localized: "Searching your network…")
        retry.isHidden = true; spinner.startAnimating()
        search = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.scan { server in
                    self.resultsScroll.isHidden = false
                    let row = self.button(server.name, detail: Self.address(of: server.url)) { [weak self] in self?.manual(server.url) }
                    let first = self.results.arrangedSubviews.isEmpty
                    self.results.addArrangedSubview(row)
                    // One press of Select then chooses it. A request the screen makes while it does
                    // not hold focus (the sign-in form is over it) is ignored.
                    if first { self.setNeedsFocusUpdate(); self.updateFocusIfNeeded() }
                }
                try Task.checkCancellation()
                status.text = results.arrangedSubviews.isEmpty
                    ? String(localized: "No local servers found. Check that Jellyfin is running on the same network.")
                    : String(localized: "Choose your local server")
            } catch where isCancellationError(error) { return }
            catch { status.text = String(localized: "Couldn’t search your network. Try again or enter an address manually.") }
            spinner.stopAnimating(); retry.isHidden = false
        }
    }

    /// `detail` is a second, smaller line: a found server's address under its name.
    private func button(_ title: String, detail: String? = nil, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(configuration: .glass())
        button.configuration?.title = title
        button.configuration?.subtitle = detail
        button.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 28, bottom: 14, trailing: 28)
        button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
        return button
    }

    /// A server's address as a person says it: without the scheme.
    private static func address(of url: URL) -> String {
        let text = url.absoluteString
        return text.range(of: "://").map { String(text[$0.upperBound...]) } ?? text
    }

    private func manual(_ url: URL? = nil) {
        SettingsContent.addSourceDraft = AddSourceDraft()
        if let url { SettingsContent.addSourceDraft?.serverURL = url.absoluteString }
        let flow = SettingsContainerViewController(rootPage: .jellyfin)
        flow.modalPresentationStyle = .fullScreen
        flow.onExit = { [weak self, weak flow] in
            flow?.dismiss(animated: true) {
                if JellyfinSession.account != nil { self?.onConnected?() }
            }
        }
        present(flow, animated: true)
    }
}
