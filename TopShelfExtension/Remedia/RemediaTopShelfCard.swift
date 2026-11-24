// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaTopShelfCard.swift
//  TopShelfExtension
//
//  A title as a large 16:9 art card, like the Apple TV app's, in Continue Watching and in Recently
//  Added alike: with the Cards style a recently added title is a card too, not a poster.
//  The app makes each card's picture (`Remedia/Remedia/RemediaTopShelfCard.swift`) and names its
//  file where the carousel's picture is named. This file is compiled into the extension only, so
//  no unit test reaches it: look at the Home screen after changing it.
//

import TVServices

enum RemediaTopShelfCard {
    /// Whether a picture's file is a card's and not the carousel's. The app's copy of this rule
    /// is `RemediaTopShelfCard.isCard` in `Remedia/Remedia/`: keep the two in step.
    static func isCard(_ fileName: String) -> Bool {
        fileName.hasPrefix("card-") && fileName.hasSuffix(".jpeg")
    }

    /// The card. tvOS draws its caption under it while it is in focus: "Show · Episode" for an
    /// episode, the title for a film or a show. With `showsProgress`, which is Continue Watching's
    /// alone, tvOS draws the progress bar on the picture: on a title that is new a bar is noise.
    static func item(_ item: TopShelfItem, showsProgress: Bool) -> TVTopShelfSectionedItem? {
        guard let playURL = RemediaLink(.play, ratingKey: item.ratingKey, server: item.serverIdentifier).url,
              let detailURL = RemediaLink(.detail, ratingKey: item.ratingKey, server: item.serverIdentifier).url
        else { return nil }
        let card = TVTopShelfSectionedItem(identifier: item.ratingKey)
        card.imageShape = .hdtv
        card.title = [item.subtitle ?? "", item.title].filter { !$0.isEmpty }.joined(separator: " · ")
        if showsProgress, item.progress > 0 { card.playbackProgress = item.progress }
        if let picture = picture(of: item) {
            card.setImageURL(picture, for: .screenScale1x)
            card.setImageURL(picture, for: .screenScale2x)
        }
        card.playAction = TVTopShelfAction(url: playURL)
        card.displayAction = TVTopShelfAction(url: detailURL)
        return card
    }

    /// The picture the app made for the card. Until it has made one, the title's wide picture as
    /// the server has it, or its poster when it has no wide picture.
    private static func picture(of item: TopShelfItem) -> URL? {
        if let name = item.compositeFileName, isCard(name),
           let file = TopShelfCache.shared.compositeFileURL(fileName: name),
           FileManager.default.fileExists(atPath: file.path) {
            return file
        }
        return URL(string: item.wideImageURL.isEmpty ? item.imageURL : item.wideImageURL)
    }
}
