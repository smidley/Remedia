// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaDispatcharrAway.swift
//  Remedia
//
//  A Dispatcharr reached from away from home is added as Xtream Codes, by the form itself: it
//  has no Remote Server switch, and tries the XC login on its own where it is needed. A proxy
//  in front of such a server usually lets only the Xtream paths out, so the Dispatcharr form's
//  playlist (`output/m3u`) answers 404 there. The form then tries its username and password as an
//  XC login on the same address, and a login that works is saved as an Xtream Codes source.
//
//  Not in an edit of a saved Dispatcharr source (`ServerRequest.remediaTriesXtream` false): Edit
//  Source hands a source over to its new address by its kind's id, and an Xtream source saved from
//  that form would be left beside the Dispatcharr one.
//

import Foundation

enum RemediaDispatcharrAway {
    /// What a failed Dispatcharr check says when no XC login is tried. A typed channel profile is said
    /// first: a Dispatcharr may answer 404 for a profile it does not have, and an XC login cannot keep one.
    static func failureCopy(for error: Error, of request: LiveTVSourceConnector.ServerRequest) -> String {
        guard case DispatcharrError.notFound = error else { return LiveTVSourceConnector.failureCopy(for: error) }
        if request.channelProfile != nil {
            return String(localized: "No Dispatcharr playlist at that address or for that channel profile. Away from home, leave the profile empty.")
        }
        return request.remediaTriesXtream
            ? String(localized: "No Dispatcharr playlist at that address. Away from home, enter a user's XC username and password.")
            : String(localized: "No Dispatcharr playlist at that address. Away from home, add it as Xtream Codes.")
    }

    /// An XC login tried after a Dispatcharr 404 and refused, or an address that is no panel either: at home
    /// that is as likely a wrong address or port as a wrong login, so both are named. A panel answers 401 and
    /// 404 alike as a refused login (`XtreamService`).
    static var neither: String {
        String(localized: "That address has no Dispatcharr playlist and didn't accept that login as Xtream Codes. Check the address, port and login.")
    }
}

extension LiveTVSourceConnector {
    /// The XC login a failed Dispatcharr check stands for: its address, username and password, after
    /// a 404 for the playlist. Nil for any other failure, in an edit, with no login typed, or with a
    /// channel profile typed, which an XC login would drop.
    func remediaXtream(standingIn request: ServerRequest, after error: Error) -> XtreamRequest? {
        guard request.remediaTriesXtream, request.channelProfile == nil, case DispatcharrError.notFound = error,
              !request.username.isEmpty, !request.password.isEmpty else { return nil }
        return try? xtreamRequest(address: request.baseURL.absoluteString, username: request.username,
                                  password: request.password)
    }

    /// The XC login tried and, if it works, saved as an Xtream Codes source. A refusal, or an address that is
    /// no panel, says `neither`; whatever else a panel says (expired, blocked) is said as the panel says it.
    func remediaConnect(asXtream xtream: XtreamRequest, name: String) async throws {
        let neither = [Self.xtreamFailureCopy(for: XtreamError.invalidLogin),
                       Self.xtreamFailureCopy(for: XtreamError.notXtream)]
        do {
            try await connect(xtream, name: name)
        } catch let error as LiveTVConnectError where neither.contains(error.message) {
            throw LiveTVConnectError.source(RemediaDispatcharrAway.neither)
        }
    }
}
