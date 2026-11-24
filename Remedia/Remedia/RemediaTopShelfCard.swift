// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaTopShelfCard.swift
//  Remedia
//
//  A title on Top Shelf, in the Cards style: a large art card, like the Apple TV app's, for
//  Continue Watching, and for Recently Added too, whose titles are cards and not posters.
//  tvOS draws a 16:9 item two across,
//  with its progress bar on the picture, and shows its title only while it is in focus. So the
//  picture says what it is: the title's wide picture with its logo in the lower left corner, or
//  its name in letters when it has no logo. `compose` draws one; `carded` is the pass over both
//  rows, called once in `TopShelfFeed.refresh`. Top Shelf's extension shows the files
//  (`TopShelfExtension/Remedia/RemediaTopShelfCard.swift`). `withoutShowsInProgress` keeps a show
//  from being the same card in both rows. The Full Screen carousel's pictures are
//  `TopShelfComposer`'s, which makes them only in that style (one marked condition there).
//

import UIKit

nonisolated enum RemediaTopShelfCard {
    /// The Human Interface Guidelines' 16:9 Top Shelf item, 908 by 512 pt, for a 4K screen. tvOS
    /// 27.2 draws it 838 pt wide at rest and 892 in focus.
    static let canvas = CGSize(width: 1816, height: 1024)
    /// Where tvOS draws a 16:9 item's progress bar, in the picture's own pixels: measured on tvOS
    /// 27.2 with a ruler for a picture, the same at rest and in focus.
    static let progressBar = CGRect(x: 87, y: 960, width: 1646, height: 17)
    /// The foot of the logo or the name: on the bar's left edge, 22 pt above the bar.
    static let corner = CGPoint(x: progressBar.minX, y: progressBar.minY - 44)
    /// The fade under the logo or the name, and under tvOS's bar: a show card's, from here down.
    private static let fade = (from: 0.45, alpha: 0.7)
    /// A card with no picture: the grey of a poster's blank.
    private static let ground = UIColor(white: 0.12, alpha: 1)
    private static let nameFont = UIFont.systemFont(ofSize: 96, weight: .bold)

    /// The card's picture. `picture` fills it from its middle; nil is a dark card. The logo is
    /// drawn when there is one, the name when there is not. Pure, so call it off the main thread.
    static func compose(picture: UIImage?, logo: UIImage?, name: String) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let card = CGRect(origin: .zero, size: canvas)
        return UIGraphicsImageRenderer(size: canvas, format: format).image { renderer in
            let context = renderer.cgContext
            ground.setFill()
            context.fill(card)
            if let picture, picture.size.width > 0, picture.size.height > 0 {
                picture.draw(in: ContinueWatchingCardCompositor.aspectFill(picture.size, in: card))
            }
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(fade.alpha).cgColor] as CFArray,
                                         locations: [0, 1]) {
                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: canvas.height * fade.from),
                                           end: CGPoint(x: 0, y: canvas.height), options: [])
            }
            context.setShadow(offset: CGSize(width: 0, height: 4), blur: 18, color: UIColor.black.withAlphaComponent(0.6).cgColor)
            if let logo, logo.size.width > 0, logo.size.height > 0 {
                let size = logoSize(logo.size)
                logo.draw(in: CGRect(x: corner.x, y: corner.y - size.height, width: size.width, height: size.height))
            } else if !name.isEmpty {
                let letters = NSAttributedString(string: name, attributes: [.font: nameFont, .foregroundColor: UIColor.white])
                let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
                // Two lines at most, short of the card's right side.
                let room = CGSize(width: canvas.width * 0.62, height: nameFont.lineHeight * 2 + 1)
                let height = letters.boundingRect(with: room, options: options, context: nil).height.rounded(.up)
                // The last line's letters stand where a logo's foot is; a tail hangs below.
                letters.draw(with: CGRect(x: corner.x, y: corner.y - nameFont.descender - height, width: room.width, height: height),
                             options: options, context: nil)
            }
        }
    }

    /// A logo's size on the card: the same area whatever its shape, so a square one and a long
    /// one weigh the same, and neither more than half the card's width or three tenths of its height.
    private static func logoSize(_ natural: CGSize) -> CGSize {
        let shape = natural.width / natural.height
        let area = canvas.width * 0.36 * canvas.height * 0.15
        var size = CGSize(width: (area * shape).squareRoot(), height: (area / shape).squareRoot())
        if size.width > canvas.width * 0.5 { size = CGSize(width: canvas.width * 0.5, height: canvas.width * 0.5 / shape) }
        if size.height > canvas.height * 0.3 { size = CGSize(width: canvas.height * 0.3 * shape, height: canvas.height * 0.3) }
        return CGSize(width: size.width.rounded(), height: size.height.rounded())
    }
}

// MARK: - The rows' cards

extension RemediaTopShelfCard {
    /// Bump when the drawing changes, so cards made the old way are made again. tvOS keeps a
    /// Top Shelf picture it has shown, by its file's name (seen in the simulator: the Home
    /// screen's own image cache), so a card drawn another way has to have another name.
    static let version = 1

    /// Whether a picture's file is a card's. `TopShelfComposer` names the carousel's pictures
    /// "<key>-<hash>.jpg" and deletes every .jpg it did not make at each refresh; a card is a
    /// .jpeg, which that prune passes by. Top Shelf's extension tells the two apart the same
    /// way: keep `TopShelfExtension/Remedia/RemediaTopShelfCard.swift` in step.
    static func isCard(_ fileName: String) -> Bool {
        fileName.hasPrefix("card-") && fileName.hasSuffix(".jpeg")
    }

    /// Both rows with a card for each title: its picture's file in `folder`, named where the
    /// carousel's picture was. `lead` is the row that leads, Continue Watching or, with nothing in
    /// progress, Recently Added; `recent` is the row after it. In the Cards style every title has
    /// a card, whichever row it is in. The Full Screen style has none: both rows come back as they
    /// came, and the cards are cleared. A title whose picture will not load, or has not come in
    /// `patience`, comes back as it came too, and a later refresh tries again.
    @MainActor
    static func carded(_ lead: [TopShelfItem], _ recent: [TopShelfItem],
                       fullScreen: Bool = TopShelfCache.shared.fullScreen,
                       folder: URL? = TopShelfCache.shared.compositeDirectoryURL(),
                       patience: Duration = RemediaTopShelfCard.patience,
                       note: @escaping @MainActor (String) -> Void = { DiagLog.notice(.topShelf, $0) },
                       load: @escaping @MainActor (URL) async -> UIImage? = { await ImageCacheManager.shared.image(for: $0, quality: .full) }
    ) async -> (lead: [TopShelfItem], recent: [TopShelfItem]) {
        guard let folder else { return (lead, recent) }
        // One refresh at a time, in the order they came, as `TopShelfComposer` takes them: an
        // earlier refresh's prune never takes a card a later one has just made.
        let earlier = inFlight
        let turn = Task { @MainActor in
            _ = await earlier?.value
            return await cards(for: lead + recent, leading: lead.count, shown: !fullScreen, in: folder,
                               patience: patience, note: note, load: load)
        }
        inFlight = turn
        let rows = await turn.value
        return (Array(rows.prefix(lead.count)), Array(rows.dropFirst(lead.count)))
    }

    @MainActor private static var inFlight: Task<[TopShelfItem], Never>?

    /// How long a refresh waits for one picture. At the card's size a picture is some 600 KB, so
    /// ten seconds is a server that is not answering, not one that is slow.
    static let patience: Duration = .seconds(10)

    /// How long a server that kept a refresh waiting is then asked for nothing.
    static let quiet: TimeInterval = 300

    /// The servers left alone, by host, each until its time.
    @MainActor static var leftAlone: [String: Date] = [:]

    /// `load(url)`, waited for as long as `patience` and no longer. The rows are written once
    /// their cards are made, and refreshes take turns, so a server that lists its titles and then
    /// sends no picture would hold the Home screen's rows, and every refresh behind this one, for
    /// the image cache's three tries of half a minute for each picture. nil when the picture has
    /// not come in time: its download goes on in the image cache, where a later refresh finds it,
    /// and its server is asked for nothing more for `quiet`, so a line of refreshes waits for it
    /// once and not once each. A picture that fails sooner (the server says it has none) is that
    /// picture's own trouble, and its server is asked for the next one.
    // ponytail: a picture that never comes from a server that sends the others is asked for first
    // after each quiet time, and that server's titles after it wait behind it. Remember such a
    // picture by its address if one is ever seen.
    @MainActor
    private static func inTime(_ url: URL, patience: Duration, note: @MainActor (String) -> Void,
                               load: @escaping @MainActor (URL) async -> UIImage?) async -> UIImage? {
        let server = url.host ?? ""
        if let until = leftAlone[server], until > Date() { return nil }
        let (answers, answer) = AsyncStream<UIImage?>.makeStream()
        Task { @MainActor in answer.yield(await load(url)) }
        let limit = Task { try? await Task.sleep(for: patience); answer.yield(nil) }
        defer { limit.cancel() }
        let began = ContinuousClock.now
        var first = answers.makeAsyncIterator()
        let picture = await first.next() ?? nil
        if picture == nil, ContinuousClock.now - began >= patience {
            leftAlone[server] = Date().addingTimeInterval(quiet)
            note("Cards: a picture did not come in \(patience), so its server is not asked again for \(Int(quiet / 60)) min")
        }
        return picture
    }

    /// Cards are drawn one at a time on a queue of their own, off the threads the app's tasks share.
    private static let easel = DispatchQueue(label: "com.smidley.remedia.top-shelf-cards", qos: .utility)

    /// `items` is both rows, the first `leading` of them the row that leads.
    @MainActor
    private static func cards(for items: [TopShelfItem], leading: Int, shown: Bool, in folder: URL, patience: Duration,
                              note: @MainActor (String) -> Void,
                              load: @escaping @MainActor (URL) async -> UIImage?) async -> [TopShelfItem] {
        var row = items
        var kept: Set<String> = []
        let began = Date()
        let there = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        for (index, item) in items.enumerated() where shown {
            guard let name = await card(for: item, in: folder, load: {
                await inTime($0, patience: patience, note: note, load: load)
            }) else { continue }
            kept.insert(name)
            row[index] = item.showing(name)
        }
        // What the rows cost, for a log sent from an Apple TV: counts, and no title. A refresh
        // that found every card there says nothing.
        let drawn = kept.subtracting(there).count, waiting = shown ? items.count - kept.count : 0
        if drawn + waiting > 0 {
            note("Cards: drew \(drawn) in \(String(format: "%.1f", Date().timeIntervalSince(began))) s, "
                 + "\(waiting) waiting for a picture (\(leading) leading, \(items.count - leading) after)")
        }
        // Every card of this refresh is kept, so a card to clear is one that was there before it.
        for file in there where isCard(file) && !kept.contains(file) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
        return row
    }

    /// The name of a title's card in `folder`, made now unless it is there. nil when its picture
    /// will not load. A logo that will not load leaves the name in letters, under the name of a
    /// card with no logo, so the logo is tried again next time.
    ///
    /// A card's picture is asked of the server at the card's size, in both rows. Measured on a
    /// Jellyfin 12.4 with artwork from TMDB: 600 KB to fetch and 7 MB to decode, where the file as
    /// the server has it is 970 KB and 27 MB. The row that leads took that file while
    /// `TopShelfComposer` fetched it for the carousel at every refresh; it now does so only in the
    /// Full Screen style, which has no cards. A card is named for the picture it shows,
    /// not for the copy it was made of, so a card made of the whole file is not made again.
    @MainActor
    private static func card(for item: TopShelfItem, in folder: URL,
                             load: @MainActor (URL) async -> UIImage?) async -> String? {
        let pictureURL = item.wideImageURL.isEmpty ? item.imageURL : item.wideImageURL
        func isThere(_ name: String) -> Bool { FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) }

        var logo: UIImage?
        if !item.logoImageURL.isEmpty {
            let withLogo = fileName(item, picture: pictureURL, logo: item.logoImageURL)
            if isThere(withLogo) { return withLogo }
            if let url = URL(string: item.logoImageURL) { logo = await load(url) }
        }
        let name = fileName(item, picture: pictureURL, logo: logo == nil ? "" : item.logoImageURL)
        if isThere(name) { return name }

        var picture: UIImage?
        if !pictureURL.isEmpty {
            guard let url = URL(string: pictureURL),
                  let loaded = await load(ArtworkSizing.fitted(url, maxPixel: Int(canvas.width))) else { return nil }
            picture = loaded
        }
        let title = self.name(of: item)
        let data: Data? = await withCheckedContinuation { drawn in
            easel.async { [picture, logo] in
                drawn.resume(returning: compose(picture: picture, logo: logo, name: title).jpegData(compressionQuality: 0.9))
            }
        }
        guard let data, (try? data.write(to: folder.appendingPathComponent(name), options: .atomic)) != nil else { return nil }
        return name
    }

    /// What a card with no logo says: an episode's show, a film's or a show's own title.
    @MainActor
    private static func name(of item: TopShelfItem) -> String {
        item.subtitle.flatMap { $0.isEmpty ? nil : $0 } ?? item.title
    }

    /// A card's file name, from what the card is made of: a title that has not changed keeps its card.
    @MainActor
    private static func fileName(_ item: TopShelfItem, picture: String, logo: String) -> String {
        // The key comes from the server: anything but letters and digits could leave the folder.
        let key = item.ratingKey.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } ? item.ratingKey : "item"
        let made = "\(version)|\(item.ratingKey)|\(picture)|\(logo)|\(name(of: item))"
        return "card-\(key)-\(made.sha256Hash().prefix(16)).jpeg"
    }
}

// MARK: - The row after: no show twice

extension RemediaTopShelfCard {
    /// Recently Added without the shows Continue Watching already lists. With both rows as cards
    /// such a show was the same picture twice:
    /// in the row that leads for its episode, and in the row after as new. It is not listed
    /// again, as the show itself, which is how a Jellyfin 12.4 lists a show with a new episode, or
    /// by a new episode of it. By id, never by name. `titles` is what the rows were made of: it
    /// says which show an episode is of.
    static func withoutShowsInProgress(_ recent: [TopShelfItem], lead: [TopShelfItem], titles: [MediaItem]) -> [TopShelfItem] {
        func ref(_ item: TopShelfItem) -> MediaItemRef { MediaItemRef(providerID: item.serverIdentifier, itemID: item.ratingKey) }
        let show = Dictionary(titles.compactMap { title in title.grandparentRef.map { (title.ref, $0) } }, uniquingKeysWith: { first, _ in first })
        let inProgress = Set(lead.compactMap { show[ref($0)] })
        return recent.filter { !inProgress.contains(show[ref($0)] ?? ref($0)) }
    }
}

// MARK: - The row after: the newest of every library

extension RemediaTopShelfCard {
    /// Recently Added: the `limit` newest titles of every library, the newest first.
    /// Top Shelf's row is where a
    /// new title shows outside the app, and it did not list them all: it was made of each
    /// library's row in the sidebar's order, merged by last watch, where titles nobody has watched
    /// all tie. A first library with ten new films filled the row, and a new episode in the library
    /// after it never showed. `rows` are the rows Home shows, so a library hidden from the sidebar,
    /// or a row switched off in Settings, stays off Top Shelf as before.
    ///
    /// The ten are picked after the row above (`lead`) is taken out: a title it shows, and a show
    /// one of its episodes is of (`withoutShowsInProgress`). Picked before, as they were, a
    /// week in which the newest titles were episodes of shows he is watching left the row short
    /// or empty with new films still unlisted.
    ///
    /// By the date added and nothing else: the merge by last watch is not used, since it puts a
    /// title someone has started first.
    @MainActor
    static func newest(in rows: CachedHomeRail, besides lead: [TopShelfItem], limit: Int) -> [TopShelfItem] {
        let libraries = rows.filter { $0.id.hasSuffix(".recentlyAdded") }
            // Watched titles and a music library's albums are left out, as before.
            .map { $0.items.filter { !$0.userState.isPlayed && $0.isMusic != true } }
        let titles = RemediaRecentlyAdded.newest(libraries)
        let above = Set(lead.map(\.ratingKey))
        let listed = TopShelfMapper.items(from: titles, limit: titles.count).filter { !above.contains($0.ratingKey) }
        return Array(withoutShowsInProgress(listed, lead: lead, titles: rows.flatMap(\.items)).prefix(limit))
    }
}

private extension TopShelfItem {
    /// The same title, naming another picture of its own.
    func showing(_ fileName: String) -> TopShelfItem {
        TopShelfItem(ratingKey: ratingKey, title: title, subtitle: subtitle, imageURL: imageURL, wideImageURL: wideImageURL,
                     logoImageURL: logoImageURL, compositeFileName: fileName, progress: progress, type: type,
                     lastWatched: lastWatched, serverIdentifier: serverIdentifier)
    }
}
