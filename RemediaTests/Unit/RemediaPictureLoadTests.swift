// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
import XCTest
import UIKit
import os
@testable import Remedia

/// How pictures are loaded: a Continue Watching card is built once, off the main thread; a poster
/// keeps the load it has in flight; and a cancelled load decodes nothing.
///
/// No test here asks anything of a network or of a server. A picture is a file the test writes
/// where the image cache keeps what it has downloaded, under an address no loader can load:
/// asked for, such an address fails at once. Waits are by the clock.
@MainActor
final class RemediaPictureLoadTests: XCTestCase {

    // MARK: - What the tests load

    /// An address no server answers (`.invalid` is never resolved): each try fails at once,
    /// and the image cache gives up after its three tries, about two seconds on.
    private func address(_ name: String) throws -> URL {
        try XCTUnwrap(URL(string: "https://remedia-test.invalid/pictures/\(name)-\(UUID().uuidString).png"))
    }

    /// Where the image cache keeps what it has downloaded for `url`.
    private func pictureFile(for url: URL) throws -> URL {
        let folder = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            .appendingPathComponent(ImageCacheManager.directoryName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(url.absoluteString.sha256Hash())
    }

    /// Puts a picture where the image cache keeps what it has downloaded for `url`, and
    /// nowhere in memory: the cache finds it on disk and asks nobody for it.
    private func keepPicture(for url: URL, size: CGSize = CGSize(width: 640, height: 360)) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(hue: 0.6, saturation: 0.6, brightness: 0.4, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(hue: 0.1, saturation: 0.5, brightness: 0.9, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: size.width / 2, y: size.height / 6,
                                                     width: size.height / 2, height: size.height / 2))
        }
        let file = try pictureFile(for: url)
        try XCTUnwrap(picture.pngData()).write(to: file)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
    }

    /// A picture on disk and not in memory, under an address of its own.
    private func pictureOnDisk(_ name: String) throws -> URL {
        let url = try address(name)
        try keepPicture(for: url)
        return url
    }

    /// A title of a made-up server, with the one picture a test gives it.
    private func title(_ kind: MediaKind, poster: URL? = nil, still: URL? = nil) -> MediaItem {
        MediaItem(ref: MediaItemRef(providerID: "jellyfin:pictures", itemID: UUID().uuidString), kind: kind,
                  title: "A Title", sortTitle: nil, overview: nil, year: nil, runtime: 1800,
                  parentRef: nil, grandparentRef: nil, episodeNumber: kind == .episode ? 1 : nil,
                  seasonNumber: kind == .episode ? 1 : nil, childProgress: nil,
                  userState: MediaUserState(isPlayed: false, viewOffset: 0, isFavorite: false, lastViewedAt: nil),
                  artwork: MediaArtwork(poster: poster, backdrop: nil, thumbnail: still, logo: nil),
                  parentArtwork: nil, grandparentArtwork: nil)
    }

    // MARK: - Waiting

    /// A wait by the clock.
    private func pause(_ seconds: Double) async {
        await withCheckedContinuation { (waited: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { waited.resume() }
        }
    }

    private func eventually(within seconds: Double = 10, _ arrived: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !arrived(), Date() < end { await pause(0.02) }
    }

    // MARK: - A Continue Watching card is built once, off the main thread

    private typealias Cards = ContinueWatchingCardCompositor

    /// Where `ContinueWatchingCardCache` keeps the card it built of `still`, `width` points wide
    /// at scale 1. The folder, the key and the "1" (its `diskVersion`) are that file's own.
    private func cardFile(of still: URL, width: Int) throws -> URL {
        try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
            .appendingPathComponent("ContinueWatchingCards", isDirectory: true)
            .appendingPathComponent("1#card#\(width)#\(still.absoluteString)".sha256Hash())
    }

    /// Home asks for one card from several places in the same moment: the cell that shows it, and
    /// each cell before it, which warms the four cards after itself. Each request built its own.
    func test_aCardAskedForSeveralTimesAtOnce_isBuiltOnce() async throws {
        let still = try pictureOnDisk("still")
        let geometry = Cards.Geometry(cardWidth: 410)
        let built = try cardFile(of: still, width: 410)
        addTeardownBlock { try? FileManager.default.removeItem(at: built) }

        let requests = (0..<5).map { _ in
            Task { @MainActor in await Cards.image(.card, for: still, geometry: geometry, scale: 1) }
        }
        var cards: [UIImage] = []
        for request in requests {
            let card = await request.value
            cards.append(try XCTUnwrap(card, "no card was built of a still that is on disk"))
        }

        XCTAssertEqual(Set(cards.map(ObjectIdentifier.init)).count, 1,
                       "five requests for one card in the same moment built it more than once")
    }

    /// A card built on an earlier day is kept on disk. It was read and decoded inside the call,
    /// which on Home is made on the main thread.
    func test_aCardKeptOnDisk_isReadWithoutHoldingTheMainThread() async throws {
        let still = try pictureOnDisk("still")   // so nobody is asked for it, should the kept card be missed
        let geometry = Cards.Geometry(cardWidth: 412)
        let kept = try cardFile(of: still, width: 412)
        try FileManager.default.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // No card the compositor builds is 37 pixels wide: the one that comes back is this one or it is not.
        let card = UIGraphicsImageRenderer(size: CGSize(width: 37, height: 21), format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 37, height: 21))
        }
        try XCTUnwrap(card.pngData()).write(to: kept)
        addTeardownBlock { try? FileManager.default.removeItem(at: kept) }

        // Queued on the main thread before the call: it has run by the call's end only if the
        // call let go of the main thread on its way.
        let mainThreadWasFree = OSAllocatedUnfairLock(initialState: false)
        DispatchQueue.main.async { mainThreadWasFree.withLock { $0 = true } }
        let found = await Cards.image(.card, for: still, geometry: geometry, scale: 1)

        XCTAssertTrue(mainThreadWasFree.withLock { $0 },
                      "a card kept on disk was read and decoded inside the caller's turn of the main thread")
        XCTAssertEqual(found?.cgImage?.width, 37,
                       "the card that came back is not the one this test kept on disk: ContinueWatchingCardCache keeps its cards under another folder, key or version, and cardFile(of:width:) has to follow")
    }

    /// A card whose still could not be fetched is not built. Its failed build must not stand in
    /// the way of the next one.
    func test_aCardThatCouldNotBeBuilt_isBuiltWhenItIsAskedForAgain() async throws {
        let still = try address("still")   // nothing on disk, and no loader: the build ends with no card
        let geometry = Cards.Geometry(cardWidth: 414)
        let built = try cardFile(of: still, width: 414)
        addTeardownBlock { try? FileManager.default.removeItem(at: built) }

        let none = await Cards.image(.card, for: still, geometry: geometry, scale: 1)
        XCTAssertNil(none, "a card was built of a still nobody has")

        try keepPicture(for: still)   // the still is there now, as a later download leaves it
        let card = await Cards.image(.card, for: still, geometry: geometry, scale: 1)
        XCTAssertNotNil(card, "a card whose build failed once was not built when it was asked for again")
    }

    // MARK: - A poster keeps the load it has in flight, and a cancelled load shows no failure card

    private func poster() -> PosterCell {
        let cell = PosterCell(frame: CGRect(x: 0, y: 0, width: 220, height: 400))
        addTeardownBlock { @MainActor in cell.prepareForReuse() }   // stops whatever the cell still loads
        return cell
    }

    /// The load a poster has in flight: its `imageLoadTask`.
    private func keptLoad(of poster: PosterCell) throws -> Task<Void, Never> {
        let kept = Mirror(reflecting: poster).children.first { $0.label == "imageLoadTask" }?.value as? Task<Void, Never>
        return try XCTUnwrap(kept, "a poster that is loading keeps no load as `imageLoadTask`: keptLoad(of:) has to follow PosterCell")
    }

    /// A page draws its rows again while a poster is still loading, and gives the poster the title
    /// it has. The poster cancelled its load and began another for the same picture.
    func test_aPosterGivenTheSamePictureAgainWhileItLoads_keepsItsLoad() async throws {
        let picture = try address("poster")   // nobody has it: its load stays in flight some two seconds
        let cell = poster()
        cell.configure(item: title(.movie, poster: picture))
        let first = try keptLoad(of: cell)

        cell.configure(item: title(.movie, poster: picture))

        XCTAssertFalse(first.isCancelled, "a poster given the same picture again cancelled the load it had in flight")
        XCTAssertEqual(try keptLoad(of: cell), first, "a poster given the same picture again began a second load of it")
    }

    /// The same picture again, which somebody else has put in memory since: the poster paints it
    /// in that pass, as it always did, and the load it had in flight, cancelled, does not take the
    /// picture off again when it comes back with none.
    func test_aPosterGivenTheSamePictureAgain_whichIsInMemoryByNow_paintsItAtOnce_andKeepsIt() async throws {
        let picture = try address("poster")   // nobody has it
        // What is on disk for it is no picture. The image cache throws such a file away and asks for
        // the picture: the file's going says that the poster's load has looked on disk, and from
        // then on that load is in flight for some two seconds.
        let file = try pictureFile(for: picture)
        try Data([0, 1, 2, 3]).write(to: file)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        let cell = poster()
        cell.configure(item: title(.movie, poster: picture))
        let first = try keptLoad(of: cell)
        await eventually(within: 10) { !FileManager.default.fileExists(atPath: file.path) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path),
                       "the image cache kept a file it cannot read as a picture: this test knows by the file's going that the poster's load has looked on disk")

        try keepPicture(for: picture)    // somebody else fetches the picture,
        let fetched = await ImageCacheManager.shared.image(for: picture)   // and has it in memory
        XCTAssertNotNil(fetched, "the picture was not loaded from where the test kept it")
        XCTAssertFalse(cell.previewArtworkLoaded, "the poster's own load was to be in flight still, with no picture")

        cell.configure(item: title(.movie, poster: picture))

        XCTAssertTrue(cell.previewArtworkLoaded,
                      "a poster given a picture that is in memory did not paint it in the same pass")
        await first.value
        XCTAssertTrue(cell.previewArtworkLoaded,
                      "the load the poster had in flight, cancelled, took the picture off again as it came back with none")
        XCTAssertNil(cell.failureTitleShown, "a poster that shows its picture has the failure card up")
    }

    /// A load that has ended is no load in flight: a poster whose picture could not be loaded asks
    /// for it again when it is given the same picture again.
    func test_aPosterWhoseLoadHasFailed_asksAgain_whenItIsGivenTheSamePictureAgain() async throws {
        let picture = try address("poster")   // nobody has it yet
        let cell = poster()
        cell.configure(item: title(.movie, poster: picture))
        await eventually(within: 15) { cell.failureTitleShown != nil }
        XCTAssertEqual(cell.failureTitleShown, "A Title", "a poster whose picture nobody has showed no failure card")

        try keepPicture(for: picture)   // the picture is there now, as a later download leaves it
        cell.configure(item: title(.movie, poster: picture))
        await eventually(within: 10) { cell.previewArtworkLoaded }

        XCTAssertTrue(cell.previewArtworkLoaded,
                      "a poster whose load had failed did not ask again when it was given the same picture again")
        XCTAssertNil(cell.failureTitleShown, "a poster that has its picture still shows the failure card")
    }

    // MARK: - A cancelled load decodes nothing, and a detail cell handed on cancels its load

    /// A cell asks for its picture and is handed on before the picture's decode has begun. The
    /// decode ran all the same: nothing a caller did could stop it.
    func test_aLoadCancelledBeforeItsPictureIsDecoded_decodesNothing() async throws {
        let picture = try pictureOnDisk("poster")
        let load = Task { @MainActor in await ImageCacheManager.shared.image(for: picture) }
        load.cancel()   // before it has had a turn: this test still holds the main actor
        let image = await load.value

        XCTAssertNil(image, "a load cancelled before it began was handed its picture all the same")
        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: picture),
                     "the picture of a load cancelled before it began was decoded, for nobody")
        let asked = await ImageCacheManager.shared.image(for: picture)
        XCTAssertNotNil(asked, "the next load of the same picture, which nobody cancelled, found none")
    }

    /// A cancelled load comes back with no picture only while the picture is in no memory. A cell
    /// given the same picture again cancels the load it had, and paints the picture from memory
    /// where another load has put it there meanwhile: "no picture" from the cancelled load would
    /// take it off again, in a cell that does not ask whether its load was cancelled.
    ///
    /// That moment, a load cancelled between its look in memory and its decode, cannot be made to
    /// order here. This load is told to look past memory, which brings it to the same place: turned
    /// away as cancelled, with nothing decoded for it and the picture in memory by then.
    func test_aCancelledLoad_isStillHandedAPictureThatIsInMemoryByThen() async throws {
        let picture = try pictureOnDisk("in-memory")
        let loaded = await ImageCacheManager.shared.image(for: picture)
        XCTAssertNotNil(loaded, "the picture was not loaded")
        XCTAssertNotNil(ImageCacheManager.shared.cachedImage(for: picture), "the picture is not in memory")

        let load = Task { @MainActor in await ImageCacheManager.shared.image(for: picture, forceRefresh: true) }
        load.cancel()   // before it has had a turn: this test still holds the main actor
        let handed = await load.value

        XCTAssertNotNil(handed, "a cancelled load came back with no picture, though the picture was in memory by then")
    }

    /// The decode is a part of its caller's task now, and must still not run on the image cache's
    /// own actor: every other load, also one that only reads memory, needs that actor for a moment.
    func test_aPicturesDecode_doesNotHoldUpLoadsThatNeedNone() async throws {
        let small = try pictureOnDisk("small")
        let inMemory = await ImageCacheManager.shared.image(for: small)
        XCTAssertNotNil(inMemory, "the small picture was not loaded")
        // Large, so that much can be asked of the image cache while it is decoded.
        let large = try address("large")
        try keepPicture(for: large, size: CGSize(width: 7000, height: 7000))

        let decoded = OSAllocatedUnfairLock(initialState: false)
        Task { @MainActor in
            _ = await ImageCacheManager.shared.image(for: large)
            decoded.withLock { $0 = true }
        }
        // The small picture is in memory: a load of it decodes nothing and has the actor for a moment.
        // Counted are the loads of it that came back while the large picture was still on its way.
        var meanwhile = 0
        let end = Date().addingTimeInterval(30)
        while !decoded.withLock({ $0 }), Date() < end {
            _ = await ImageCacheManager.shared.image(for: small)
            if !decoded.withLock({ $0 }) { meanwhile += 1 }
        }

        XCTAssertTrue(decoded.withLock { $0 }, "the large picture was not decoded in thirty seconds")
        XCTAssertGreaterThan(meanwhile, 4, "loads that needed no decode waited for another picture's decode to end: the decode ran on the image cache's own actor")
    }

    /// The load a detail cell keeps, where it keeps one: `imageTask` of the view the cell shows.
    private func keptLoad(in cell: UICollectionViewCell, showing view: String) -> Task<Void, Never>? {
        guard let shown = Mirror(reflecting: cell).children.first(where: { $0.label == view })?.value else { return nil }
        return Mirror(reflecting: shown).children.first { $0.label == "imageTask" }?.value as? Task<Void, Never>
    }

    /// Waits for the load `cell` began for `picture` to be over: the load itself where the cell
    /// keeps it, else the time a load nobody stopped needs to decode a picture that is on disk.
    private func loadIsOver(in cell: UICollectionViewCell, showing view: String, of picture: URL) async {
        if let kept = keptLoad(in: cell, showing: view) {
            await kept.value
        } else {
            await eventually(within: 2) { ImageCacheManager.shared.cachedImage(for: picture) != nil }
        }
    }

    /// The card a season's page lists its episodes as, and Search an episode it found, is handed on
    /// to another episode as its list scrolls. It went on loading the still it had shown. (A show's
    /// own episode rail is `RemediaEpisodeCardCell`, below.)
    func test_anEpisodeCardHandedOn_stopsLoadingTheStillItShowed() async throws {
        let still = try pictureOnDisk("episode")
        let cell = EpisodeCollectionCell(frame: CGRect(x: 0, y: 0, width: 410, height: 440))
        cell.configure(episode: title(.episode, still: still), showSeasonPrefix: false)
        cell.prepareForReuse()   // handed on before its load has had a turn
        await loadIsOver(in: cell, showing: "episodeView", of: still)
        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: still),
                     "an episode card handed on went on loading the still it had shown")

        cell.configure(episode: title(.episode, still: still), showSeasonPrefix: false)
        await eventually { ImageCacheManager.shared.cachedImage(for: still) != nil }
        XCTAssertNotNil(ImageCacheManager.shared.cachedImage(for: still),
                        "an episode card given an episode after it was handed on did not load its still")
    }

    /// A trailer is the same card, with a load of its own.
    func test_aTrailerCardHandedOn_stopsLoadingThePictureItShowed() async throws {
        let picture = try pictureOnDisk("trailer")
        let trailer = BelowFoldTrailer(id: "trailer", title: "A Trailer", artworkURL: picture, durationFormatted: nil,
                                       providerID: "jellyfin:pictures")
        let cell = EpisodeCollectionCell(frame: CGRect(x: 0, y: 0, width: 410, height: 440))
        cell.configure(trailer: trailer)
        cell.prepareForReuse()
        await loadIsOver(in: cell, showing: "episodeView", of: picture)
        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: picture),
                     "a trailer card handed on went on loading the picture it had shown")

        cell.configure(trailer: trailer)
        await eventually { ImageCacheManager.shared.cachedImage(for: picture) != nil }
        XCTAssertNotNil(ImageCacheManager.shared.cachedImage(for: picture),
                        "a trailer card given a trailer after it was handed on did not load its picture")
    }

    /// And a cell of the Cast & Crew rail.
    func test_aCastCellHandedOn_stopsLoadingThePhotoItShowed() async throws {
        let photo = try pictureOnDisk("person")
        let cell = CastCollectionCell(frame: CGRect(x: 0, y: 0, width: 260, height: 340))
        cell.configure(name: "A Name", subtitle: "A Part", imageURL: photo)
        cell.prepareForReuse()
        await loadIsOver(in: cell, showing: "castView", of: photo)
        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: photo),
                     "a cast cell handed on went on loading the photo it had shown")

        cell.configure(name: "A Name", subtitle: "A Part", imageURL: photo)
        await eventually { ImageCacheManager.shared.cachedImage(for: photo) != nil }
        XCTAssertNotNil(ImageCacheManager.shared.cachedImage(for: photo),
                        "a cast cell given a person after it was handed on did not load the photo")
    }

    /// A cancelled load comes back at once now, with no picture, also when the picture is one
    /// nobody has fetched yet. A poster handed on while it loads, to a title with the same picture,
    /// must not take that for a failure: its failure card stood over the load after it.
    func test_aPostersCancelledLoad_putsNoFailureCardUp() async throws {
        let picture = try address("poster")   // nobody has it: a load of it that nobody stops takes some two seconds
        let cell = poster()
        cell.configure(item: title(.movie, poster: picture))
        let first = try keptLoad(of: cell)
        cell.prepareForReuse()                                  // handed on: the load is cancelled
        cell.configure(item: title(.movie, poster: picture))   // and another begins
        await first.value                                       // the cancelled one is back, with no picture

        XCTAssertNil(cell.failureTitleShown,
                     "a load that was cancelled put the failure card up, while the load after it was still on its way")
    }

    // MARK: - The review's finds: Remedia's own cards, a card given another title in place, a poster's stale picture

    /// The loads one of Remedia's own cards keeps: its `imageTask`, or its `loads`, on the cell's
    /// own class or one above it.
    private func loadsKept(by cell: UICollectionViewCell) -> [Task<Void, Never>] {
        var kept: [Task<Void, Never>] = []
        var mirror: Mirror? = Mirror(reflecting: cell)
        while let level = mirror {
            for child in level.children {
                if child.label == "imageTask", let task = child.value as? Task<Void, Never> { kept.append(task) }
                if child.label == "loads", let tasks = child.value as? [Task<Void, Never>] { kept += tasks }
            }
            mirror = level.superclassMirror
        }
        return kept
    }

    /// Waits for the loads a card began to be over: the loads themselves where the card kept them
    /// (`kept`, read before the card was handed on), else the time a load nobody stopped needs to
    /// decode a picture that is on disk.
    private func over(_ kept: [Task<Void, Never>], of picture: URL) async {
        if kept.isEmpty {
            await eventually(within: 2) { ImageCacheManager.shared.cachedImage(for: picture) != nil }
        } else {
            for load in kept { await load.value }
        }
    }

    /// A show's own episode rail, the rail with the most cards, is Remedia's card. Handed on to
    /// another episode as the rail scrolls, it went on loading the still it had shown.
    func test_aCardOfAShowsEpisodeRailHandedOn_stopsLoadingTheStillItShowed() async throws {
        let still = try pictureOnDisk("rail")
        let cell = RemediaEpisodeCardCell(frame: CGRect(x: 0, y: 0, width: 410, height: 320))
        cell.configure(episode: title(.episode, still: still), point: RemediaSeasonProgress.Point())
        let kept = loadsKept(by: cell)
        cell.prepareForReuse()   // handed on before its load has had a turn
        await over(kept, of: still)
        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: still),
                     "a card of a show's episode rail handed on went on loading the still it had shown")

        cell.configure(episode: title(.episode, still: still), point: RemediaSeasonProgress.Point())
        await eventually { ImageCacheManager.shared.cachedImage(for: still) != nil }
        XCTAssertNotNil(ImageCacheManager.shared.cachedImage(for: still),
                        "a card of the rail given an episode after it was handed on did not load its still")
    }

    /// A show library lists hundreds of shows as cards, each with a wide picture and a logo. A card
    /// handed on as the list scrolls went on loading both.
    func test_aShowCardHandedOn_stopsLoadingThePicturesItShowed() async throws {
        let wide = try pictureOnDisk("show")
        let cell = RemediaShowCardCell(frame: CGRect(x: 0, y: 0, width: 410, height: 231))
        cell.configure(item: title(.show, still: wide))
        let kept = loadsKept(by: cell)
        cell.prepareForReuse()
        await over(kept, of: wide)
        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: wide),
                     "a show card handed on went on loading the picture it had shown")

        cell.configure(item: title(.show, still: wide))
        await eventually { ImageCacheManager.shared.cachedImage(for: wide) != nil }
        XCTAssertNotNil(ImageCacheManager.shared.cachedImage(for: wide),
                        "a show card given a show after it was handed on did not load its picture")
    }

    /// And a card of the row under a holiday's large card, which is the same card as the large one.
    func test_aHolidayCardHandedOn_stopsLoadingThePicturesItShowed() async throws {
        let wide = try pictureOnDisk("holiday")
        let cell = RemediaFeaturedRowCardCell(frame: CGRect(x: 0, y: 0, width: 410, height: 231))
        cell.configure(name: "A Title", line: "Movie", picture: wide)
        let kept = loadsKept(by: cell)
        cell.prepareForReuse()
        await over(kept, of: wide)
        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: wide),
                     "a holiday's card handed on went on loading the picture it had shown")

        cell.configure(name: "A Title", line: "Movie", picture: wide)
        await eventually { ImageCacheManager.shared.cachedImage(for: wide) != nil }
        XCTAssertNotNil(ImageCacheManager.shared.cachedImage(for: wide),
                        "a holiday's card given a title after it was handed on did not load its picture")
    }

    /// A card that is given another episode in place, with no `prepareForReuse` between (a season's
    /// list drawn again), kept only the load it began last: the one before ran to its end.
    func test_anEpisodeCardGivenAnotherEpisodeInPlace_stopsLoadingTheStillItShowedBefore() async throws {
        let before = try pictureOnDisk("before")
        let after = try pictureOnDisk("after")
        let cell = EpisodeCollectionCell(frame: CGRect(x: 0, y: 0, width: 410, height: 440))
        cell.configure(episode: title(.episode, still: before), showSeasonPrefix: false)
        cell.configure(episode: title(.episode, still: after), showSeasonPrefix: false)   // before the first load has had a turn
        await eventually { ImageCacheManager.shared.cachedImage(for: after) != nil }
        XCTAssertNotNil(ImageCacheManager.shared.cachedImage(for: after), "the card did not load the still of the episode it was given")
        await pause(0.5)   // a load nobody stopped has decoded its picture long before this

        XCTAssertNil(ImageCacheManager.shared.cachedImage(for: before),
                     "a card given another episode in place went on loading the still it had shown before")
    }

    /// The picture a poster shows.
    private func picture(shownBy cell: PosterCell) -> UIImage? {
        let view = Mirror(reflecting: cell).children.first { $0.label == "posterView" }?.value as? UIView
        return view?.value(forKey: "image") as? UIImage
    }

    /// A slot of a library's list is given another title in place, with no `prepareForReuse` (a
    /// page of the list that lands again), and that title a second time once its picture is in
    /// memory but before the slot's own load of it has come back. The poster cancelled that load
    /// and, taking the picture it still showed for the new title's, stayed on the title before's.
    func test_aPosterGivenAnotherTitleInPlace_showsThatTitlesPicture_onceItIsInMemory() async throws {
        let old = try pictureOnDisk("old")   // 640 by 360
        let cell = poster()
        cell.configure(item: title(.movie, poster: old))
        await eventually { cell.previewArtworkLoaded }
        XCTAssertNotNil(picture(shownBy: cell), "the poster did not load the picture of its first title")

        let new = try address("new")   // nobody has it
        // What is on disk for it is no picture: the file's going says that the poster's load has
        // looked on disk, and from then on that load is in flight for some two seconds.
        let file = try pictureFile(for: new)
        try Data([0, 1, 2, 3]).write(to: file)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        cell.configure(item: title(.movie, poster: new))   // the slot's next title, in place
        let load = try keptLoad(of: cell)
        await eventually(within: 10) { !FileManager.default.fileExists(atPath: file.path) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path),
                       "the image cache kept a file it cannot read as a picture: this test knows by the file's going that the poster's load has looked on disk")
        try keepPicture(for: new, size: CGSize(width: 300, height: 300))   // somebody else fetches the picture,
        let fetched = await ImageCacheManager.shared.image(for: new)       // and has it in memory
        XCTAssertNotNil(fetched, "the new title's picture was not loaded from where the test kept it")
        XCTAssertNotEqual(picture(shownBy: cell)?.size.width, picture(shownBy: cell)?.size.height,
                          "the poster's own load of the new picture was to be in flight still, and the poster not yet showing it")

        cell.configure(item: title(.movie, poster: new))   // the same page lands again
        await load.value                                   // the cancelled load is back

        let shown = try XCTUnwrap(picture(shownBy: cell), "the poster shows no picture")
        XCTAssertEqual(shown.size.width, shown.size.height, accuracy: 0.5,
                       "the poster shows the picture of the title it had before (640 by 360), where its new title's (300 by 300) is in memory")
        XCTAssertTrue(cell.previewArtworkLoaded, "the poster says it has no picture of its title")
        XCTAssertNil(cell.failureTitleShown, "a poster whose picture is in memory has the failure card up")
    }
}
