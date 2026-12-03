// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideGate.swift
//  Remedia
//
//  A look at a Live TV guide's prolog before XMLParser reads it. A guide comes from whoever runs
//  the source, often over plain http, and XMLParser can hang or stop the app on a DOCTYPE whose
//  declarations make a small file a large one (the SVG gate, `RemediaSVGGate`, met the same).
//  An XMLTV guide needs none of that: at most a plain `<!DOCTYPE tv SYSTEM "xmltv.dtd">`, which
//  the parser does not fetch. So everything before the first tag is read as bytes, with no second
//  parser, and a guide is refused when it has an internal subset, any other declaration, text, or
//  an encoding whose bytes are not read as ASCII is (UTF-16, UTF-7, EBCDIC): there a subset could
//  be spelled in bytes this scan does not see. A refused guide fails as one that cannot be read.
//
//  ponytail: only the prolog is looked at; a tag of very many attributes in the body is still the
//  parser's to read. Count attributes in the bytes, as `RemediaSVGGate.scan` does, if that is met.
//

import Foundation

nonisolated enum RemediaGuideGate {
    /// Encodings a declaration may name: each reads every ASCII byte as that character.
    private static let asciiFamily = ["utf-8", "utf8", "us-ascii", "ascii", "iso-8859-", "iso8859-",
                                      "iso_8859", "latin1", "windows-125", "windows-874", "cp125",
                                      "koi8-", "euc-", "gb2312"]

    static func passes(_ data: Data) -> Bool {
        data.withUnsafeBytes { passes($0.bindMemory(to: UInt8.self)) }
    }

    private static func passes(_ b: UnsafeBufferPointer<UInt8>) -> Bool {
        var i = b.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
        var sawDoctype = false

        func at(_ s: String) -> Bool { b[i...].starts(with: Array(s.utf8)) }
        /// Moves past the opener and then past the next `s`, or says there is none.
        func past(_ s: String, after opener: Int) -> Bool {
            i += opener
            let t = Array(s.utf8)
            while i + t.count <= b.count {
                if b[i..<(i + t.count)].elementsEqual(t) { i += t.count; return true }
                i += 1
            }
            return false
        }

        while i < b.count {
            switch b[i] {
            case 0x20, 0x09, 0x0A, 0x0D:
                i += 1
            case UInt8(ascii: "<"):
                if at("<?") {
                    let start = i
                    guard past("?>", after: 2) else { return false }
                    let isDeclaration = b[start...].starts(with: Array("<?xml".utf8))
                        && [0x20, 0x09, 0x0A, 0x0D].contains(b[start + 5])
                    if isDeclaration, !declaresASCIIFamily(b[start..<i]) { return false }
                } else if at("<!--") {
                    guard past("-->", after: 4) else { return false }
                } else if at("<!DOCTYPE") {
                    guard !sawDoctype, closesWithoutSubset(b, from: &i) else { return false }
                    sawDoctype = true
                } else {
                    // The first tag: a name must start it, which a NUL (UTF-16, UCS-4) does not.
                    guard i + 1 < b.count else { return false }
                    let c = b[i + 1]
                    return c >= 0x80 || c == UInt8(ascii: "_") || c == UInt8(ascii: ":")
                        || (c | 0x20) >= UInt8(ascii: "a") && (c | 0x20) <= UInt8(ascii: "z")
                }
            default:
                return false
            }
        }
        return false
    }

    /// Reads a DOCTYPE to its `>`: quoted ids are passed over, and a `[` outside them is a subset.
    private static func closesWithoutSubset(_ b: UnsafeBufferPointer<UInt8>, from i: inout Int) -> Bool {
        i += 9
        var quote: UInt8?
        while i < b.count {
            let c = b[i]
            i += 1
            if let q = quote {
                if c == q { quote = nil }
            } else if c == UInt8(ascii: "\"") || c == UInt8(ascii: "'") {
                quote = c
            } else if c == UInt8(ascii: "[") {
                return false
            } else if c == UInt8(ascii: ">") {
                return true
            }
        }
        return false
    }

    /// The XML declaration names no encoding, or one of `asciiFamily`.
    private static func declaresASCIIFamily(_ decl: Slice<UnsafeBufferPointer<UInt8>>) -> Bool {
        let text = String(decoding: decl, as: UTF8.self).lowercased()
        guard let key = text.range(of: "encoding") else { return true }
        let rest = text[key.upperBound...].drop { $0 == " " || $0 == "=" || $0 == "\t" || $0 == "\n" || $0 == "\r" }
        guard let q = rest.first, q == "\"" || q == "'" else { return false }
        let name = rest.dropFirst().prefix { $0 != q }
        return asciiFamily.contains { name.hasPrefix($0) }
    }
}
