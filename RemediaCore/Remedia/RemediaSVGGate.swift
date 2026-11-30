// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaSVGGate.swift
//  Remedia
//
//  A second look at an SVG before SwiftDraw draws it. A channel's logo comes from whoever runs
//  the playlist, often over plain http, and SwiftDraw crashes, hangs or takes a gigabyte on files
//  that `SVGSafetyCheck` (in `SVGRasterizer.swift`) lets through. Each rule here is one such case,
//  found on 2026-11-18 by fuzzing SwiftDraw 0.29.0 and 0.30.0 behind that check or by trying files
//  written for it, and `SVGRasterizerTests` has a file of each. The app drew with 0.29.0 then.
//  It draws with 0.30.0 since 2026-11-30, when the same files were run again and the rules for
//  what 0.30.0 newly draws were added: text on a path, markers, pattern tiles, dashes, white
//  space in a text and the selector matcher (`refusedElements`, `isNoDashes`, `spacesAUnit`,
//  `maxRuleTests`). Filters are switched off where the file is drawn (`SVGRasterizer.swift`).
//
//  The rule of the whole file: read wider than SwiftDraw reads, never narrower. Whatever it might
//  follow is counted, and what cannot be counted is refused. A refused logo is a channel shown by
//  its name.
//
//  Everything is read as bytes: a "#" or a bracket is one whatever comes before it. A text that
//  SwiftDraw would read otherwise a character at a time is refused (`readsAsBytes`).
//
//  Swift compares and hashes a text that ASCII does not hold through a normalizer, in this gate,
//  in `SVGSafetyCheck` and in SwiftDraw alike, and the normalizer puts each run of combining marks
//  in order in time that grows with the square of the run. So a run is held short wherever a file
//  names something (`marksAreFew`): in what a parser hands over, and in a tag's names before any
//  parser reads them (`scan`), since a parser hashes those itself.
//
//  Some of it is below SVG, in XMLParser, which that check and SwiftDraw read the file with too:
//  a tag of very many attributes, very many namespace prefixes in scope, and a DOCTYPE whose
//  entities, default attributes or enumerations make a small file a large one. A parser has done
//  its work on a tag before its delegate hears of the tag, so a tag's attributes, an enumeration's
//  names and the file's `&` are counted in the file's own bytes before any parser reads them
//  (`scan`), and the rest as the DOCTYPE and each tag are told. After an error inside a DOCTYPE a
//  delegate is told nothing more while the parser reads the DOCTYPE to its end, so its attribute
//  declarations are counted in the bytes too. That is why this gate is asked before
//  `SVGSafetyCheck`, which takes 40 seconds over four megabytes of `<svg/>` and stops the app on
//  an entity that holds three paths it refuses.
//
//  The parser is never stopped where it tells of an error. XMLParser frees what it reads from as it
//  is stopped, and where the error is an encoding the file's bytes are not in, it goes on to use
//  that: `encoding="ascii"` and one byte that is not ASCII stopped the app (found 2026-11-18).
//
//  At a SwiftDraw bump, read again what it inherits (`State` in `LayerTree.Builder`), how it reads
//  a reference (`scanStringFunction`, `URL(maybeData:)`, `fragmentID`), that it looks an attribute
//  up in the `style` first (`Attributes.parse`), which elements it passes over (`SAXParser`), how
//  it reads a stylesheet (`removeCSSComments`, `scanAtttributes`, `parseCSSBlocks`,
//  `splitTopLevel`), how it finds the point a closepath leaves it at (`LayerTree.Path.location`),
//  how it finds what a link, a paint or a mask names (`firstGraphicsElement`, and each
//  `first(where:)` of `LayerTree.Builder`), what it does with the sheets for each element
//  (`presentationAttributes(for:styles:)`, `parseSelectorEntries`), how it keeps an element's text
//  (`foundCharacters` in `SAXParser`), how it finds the picture in an address (`decodedData`,
//  `makeImageContents`), how it reads and keeps a list of dashes (`parseDashArray`,
//  `makeDashLength`) and where its scanner stops in a value (`scanString(upTo:preservingStrings:)`,
//  `scanStrings`), where it takes characters out of a text it then compares or hashes, which joins
//  two runs of marks (`URL(maybeData:)`, `removeCSSComments`, `parseTransform`), and how it asks
//  whether an element's namespace is one it reads (`validNamespaces` in `SAXParser`): the rules
//  here mirror those. Five rules are for `SVGSafetyCheck` itself, which is not changed: read again
//  what it keeps its counts under (`scopes`), where it looks for a reference (`urlReferences`) and
//  how its parser is set (a namespace declaration is an attribute to it) when it is.
//
//  And read what a new SwiftDraw draws that the one before did not: each new kind wants a rule
//  here before the bump. For 0.30.0 those were `makeTextPathContents`, `makeMarkerLayer` and
//  `makePattern` in `LayerTree.Builder`, the dashes and their offset (`setLineDash`), `Matcher`
//  in `DOM.StyleSheet.Selector` with `parseCSSBlocks`, which says where a rule's selectors begin
//  and end, and the filter layers (`SVG.Options.disableFilters`).
//

import Foundation
import ImageIO

nonisolated enum RemediaSVGGate {
    /// What one drawing may come to, and how deep: the numbers `SVGSafetyCheck` goes by. An element
    /// is one, and so is whatever else costs SwiftDraw about as much, each time it is drawn:
    static let maxExpandedElements = 20_000
    static let maxDepth = 64
    /// a kilobyte of an element's own attributes (a path of 10 KB drawn 19,000 times is a gigabyte),
    static let bytesAUnit = 1024
    /// 50,000 bytes it walks back from a closepath to the move before it, which it does for each
    /// closepath: "M0 0" and then "l1 1z" 200,000 times takes eleven seconds,
    static let walkedAUnit = 50_000
    /// and 256 for the square of a run of closepaths: 10,000 in a row take three seconds.
    static let runSquaresAUnit = 256
    /// A character of text is one as well, and one `<text>` may hold this many: SwiftDraw lays a run
    /// out in time that grows with the square of its length (10,000 characters take three seconds).
    static let maxTextCharacters = 1_000
    /// SwiftDraw looks every name of a font list up again for each text under it: a list of 1,000
    /// over 19,000 texts takes a minute.
    static let maxFontNames = 16
    /// It reads a list of points at 3.6 µs a byte: four megabytes take thirteen seconds.
    static let maxPointsBytes = 256 * 1024
    /// References a file may make, each counted once for every element that makes or inherits it.
    static let maxReferences = 100_000
    /// SwiftDraw 0.29.0 takes a stylesheet's comments out with a pattern that starts again at every
    /// "/*" a line leaves open, and reads to the line's end each time: 10,000 of them on one line
    /// take four seconds. This many bytes of such reading are allowed, twice the largest file.
    static let maxCommentScan = 8 * 1024 * 1024
    /// SwiftDraw finds what a `use` names by going through the drawing from its top, and what a
    /// paint, a mask, a clip path or a filter names by going through its list of them, each time it
    /// draws the element: 9,500 uses of an id that nothing has take fifteen seconds. 256 elements
    /// gone through are one.
    static let stepsAUnit = 256
    /// A transform list is kept for each time its element is drawn, at 230 bytes a transform:
    /// eight times what another attribute costs.
    static let transformBytesAUnit = 128
    /// SwiftDraw looks every element up in every `<style>` there is, by its name, its id and each
    /// of its classes, each time it draws it: 5,000 small groups with a sheet each take seventeen
    /// seconds, and a shape of 5,000 classes drawn 1,900 times takes seven. So 16 classes are one,
    static let classesAUnit = 16
    /// and this many lookups are allowed: what the drawing comes to, times its sheets.
    static let maxSheetLookups = 400_000
    /// What the stylesheets may hold. SwiftDraw 0.29.0 reads a rule in 36 µs and a declaration in
    /// 12 µs, one of a `style` attribute among them.
    static let maxSelectors = 5_000
    static let maxDeclarations = 50_000
    /// It keeps a rule's declarations once for each selector of the rule's list, at 49 bytes a
    /// declaration: 10,000 selectors over 10,000 declarations are more than a gigabyte.
    static let maxSelectorDeclarations = 4_000_000
    /// And it copies what a selector has so far each time the selector comes again: 100,000 rules
    /// for one class, each with a property of its own, take half a minute.
    static let maxSelectorCopies = 50_000_000
    /// XMLParser holds each attribute of a tag against those before it: one tag with 330,000
    /// takes half a minute, in each parser that reads the file.
    static let maxAttributes = 1_024
    /// And it hashes the names of a tag's attributes as it hands them to its delegate, through
    /// Swift's normalizer (`maxMarksInARow`), before the delegate can say no: 79 attributes named
    /// with 49 KB of combining marks each took each check seventeen seconds and the app as it
    /// shipped twenty-seven. This many bytes that ASCII does not hold in one tag, its values aside.
    static let maxNameBytesOutsideASCII = 1_024
    /// XMLParser holds each name of an enumeration in a DOCTYPE (`<!ATTLIST rect a (b|c|d) "b">`)
    /// against those before it, and lets the list go one name inside the other: one enumeration of
    /// 20,000 names, a file of 129 kilobytes, stops the app in the parser's own code, and 32 of
    /// 12,000 take three seconds. So in a file with a DOCTYPE, this many `|` between two `<`.
    static let maxEnumerated = 64
    /// A DOCTYPE can give every element of a name attributes by default (1,000 of them on 19,000
    /// shapes take 13 seconds, a megabyte on 400,000 elements 25), and its declarations take time
    /// by themselves: this many declarations, this many bytes of defaults in all, and this many
    /// bytes given to the file's elements, which are not in the file's own four megabytes.
    static let maxAttributeDeclarations = 32
    static let maxDefaultBytes = 1_024
    static let maxDefaultedBytes = 1024 * 1024
    /// After an error inside a DOCTYPE, XMLParser tells its delegate nothing more and reads the
    /// DOCTYPE to its end all the same: 100,000 attribute declarations behind an error took it four
    /// seconds and 200,000 attributes in one declaration twenty, with none of the limits above
    /// asked. So they are counted in the file's bytes too: `maxAttributeDeclarations` times
    /// `<!ATTLIST`, and this many bytes of them in all, each from its `<` to the next.
    static let maxAttributeListBytes = 4 * 1024
    /// XMLParser looks a prefix up among all that are in scope: 200 tags of 1,000 prefixed
    /// attributes each, under 60,000 prefixes, take three seconds in each parser.
    static let maxPrefixes = 256
    static let maxEntities = 1_000
    /// Where a DOCTYPE declares entities, the file may hold this many `&`: a reference to one
    /// costs XMLParser 0.7 µs, a million and a half of them a second,
    static let maxReferencesToEntities = 65_536
    /// and the longest entity times the `&` in the file, which is the most they can grow to, may
    /// be this much.
    static let maxEntityBytes = 2 * 1024 * 1024
    /// The gate looks up each stretch a `url(...)` might name an id with (`urlPieces`) a byte at a
    /// time, and stretches that start one inside the other share their bytes: a file of four
    /// megabytes held 153 MB of them, in 2,100 attributes of forty stretches each, and kept the
    /// gate itself busy for eighteen seconds. This many bytes of stretches in the whole file.
    static let maxPieceBytes = 1024 * 1024
    /// SwiftDraw 0.29.0 does everything in a nested `<svg>` twice, and in one inside that four
    /// times (`cost`). So a drawing may be this many deep,
    static let maxNestedDrawings = 3
    /// and its elements' attributes, each counted as often as it is read, may come to what a file
    /// with no drawing inside another can hold: two megabytes of paths read twice took 2.9
    /// seconds. A DOCTYPE's entities grow attributes as well: 3.7 MB of paths and 2.1 MB more
    /// from 524 references took 3.5.
    static let maxReadBytes = 4 * 1024 * 1024
    /// SwiftDraw 0.29.0 copies an element's whole text each time the parser hands it more of it,
    /// and the parser hands a run over at each line end written as two bytes, at each entity and
    /// at each CDATA section: 1.4 million such line ends took half a minute. This many UTF-16
    /// units copied: at 15 ps a unit, a quarter of a second.
    static let maxCopiedText = 1 << 34
    /// A picture in a `data:` address is a few bytes of file and as many pixels as its header
    /// says: 30,000 by 30,000, a megabyte of file, took 888 MB. This many pixels in all the
    /// file's pictures (4,000 by 4,000 took 35 MB),
    static let maxPicturePixels = 16 * 1024 * 1024
    /// and this many pictures in one address: the frames of a GIF, the pages of a TIFF.
    static let maxPicturesInOne = 64
    /// SwiftDraw finds a font for each different character of a text that ASCII has not: 19,000
    /// of them took four seconds. Such a character counts as this many.
    static let unitsOutsideASCII = 8
    /// The size of an `<svg>` is a few numbers. `SVGSafetyCheck` reads a `width`, a `height` and
    /// a `viewBox` with a pattern and keeps 400 bytes for each number it finds: a `viewBox` of
    /// two million numbers took 813 MB.
    static let maxSizeBytes = 256
    /// SwiftDraw 0.30.0 keeps about 260 bytes for each white space of a text while it lays the
    /// text out (two million took 524 MB), and goes through them again each time the text is
    /// drawn. This many count as one character.
    static let spacesAUnit = 16
    /// SwiftDraw 0.30.0 holds each element against each rule whose last step could pick it, a
    /// step of the selector at a time, and keeps what it found for the element: 0.6 µs and 100
    /// bytes for a rule of one name, 280 bytes for one of seven steps. 4,900 rules for one class
    /// over 3,000 shapes took nine seconds, 1,000 of seven steps over 9,000 a gigabyte. A selector
    /// is one and one more for every two bytes of it, which is more than its steps, and this many
    /// are allowed. A selector that is one plain name, class or id is held against the elements
    /// that have it, as SwiftDraw holds it, and any other against all the drawing comes to.
    static let maxRuleTests = 2_000_000
    /// `SVGSafetyCheck` keeps what it counts under the id of the innermost element that has one,
    /// and looks that id up three times for each element under it and once for each reference: a
    /// long id is hashed each time. One of 200 KB over 19,000 shapes took it six seconds, and one
    /// of four megabytes that held 599,000 `url(#a)` more than two minutes. An id may be this long,
    static let maxIDBytes = 1_024
    /// and this long when ASCII does not hold it: Swift hashes such a string through a
    /// normalizer, twenty to fifty times slower (1,024 bytes of combining marks under 90,000
    /// references took four seconds).
    static let maxIDBytesOutsideASCII = 128
    /// The normalizer puts each run of combining marks in order, in time that grows with the
    /// square of the run, each time a text is compared or hashed: a reference named with 128 KB
    /// of them took `SVGSafetyCheck` four seconds and one of 900 KB thirty-seven, a class of them
    /// took SwiftDraw two and a half, and a selector seven. A name, an attribute's value, a
    /// namespace's address and a stylesheet may hold this many in a row: Unicode's own limit for
    /// text that can be put in order as it streams (UAX #15), far more than any language writes.
    static let maxMarksInARow = 30
    /// The gate asks ImageIO about each picture and each of its frames, 11 µs a frame, and
    /// SwiftDraw decodes each: 3,000 pictures of 64 frames each took the gate two seconds. This
    /// many pictures and frames in the whole file.
    static let maxPictures = 1_024
    /// SwiftDraw 0.29.0 reads a stylesheet's values and a list of fonts with a scanner that stops
    /// at each quote and each round bracket, 1.5 µs a stop, and reads a sheet twice: 1.75 million
    /// pairs of brackets in a stylesheet took five seconds, 1.9 million pairs of quotes in a
    /// `font-family` three. This many quotes and opening brackets in the file's stylesheets,
    /// styles and lists of fonts.
    static let maxScannerStops = 100_000

    static func passes(_ data: Data) -> Bool {
        guard let ampersands = scan(data) else { return false }
        let reader = Reader(ampersands: ampersands)
        let parser = XMLParser(data: data)
        parser.delegate = reader
        // As SwiftDraw's own parser is set: an element is told from its namespace.
        parser.shouldProcessNamespaces = true
        // And the reader is told of each prefix, to count those in scope.
        parser.shouldReportNamespacePrefixes = true
        return parser.parse() && reader.isBounded
    }

    // MARK: Before a parser

    /// The `&` in the file, or nil when the file is refused: for a tag of too many attributes, for
    /// an enumeration of too many names, for too many attribute declarations or too many bytes of
    /// them, or because its bytes cannot be counted. An attribute has an `=`, and its value holds
    /// no `<`, so no tag has more attributes than there are `=` between one `<` and the next: more
    /// than that in a comment or a text is refused with it. The names of an enumeration have a `|`
    /// between them and no `<`, and only a DOCTYPE has enumerations. An attribute declaration is
    /// `<!ATTLIST` and what follows to its `>`, with no `<` between. A tag's names stand outside
    /// its values, and a value ends at the quote it began with and holds no `<`: so the bytes
    /// outside ASCII that stand in no quotes between a `<` and its `>` are at least those of the
    /// tag's names (`maxNameBytesOutsideASCII`), in every encoding `readsAsASCII` lets through.
    /// What begins `<!` or `<?` is a comment, a declaration or an instruction, and has none.
    /// More than that after a `<` inside a comment or a CDATA section is refused with it.
    static func scan(_ data: Data) -> Int? {
        guard readsAsASCII(data) else { return nil }
        let enumerated = data.range(of: Data("<!DOCTYPE".utf8)) == nil ? Int.max : maxEnumerated
        let declaration = Array("!ATTLIST".utf8)
        return data.withUnsafeBytes { bytes -> Int? in
            var (attributes, names, ampersands) = (0, 0, 0)
            var (declarations, declared, inDeclaration) = (0, 0, false)
            // Whether a byte stands in a tag, the quote of the value it stands in (0 in none), and
            // the tag's bytes outside ASCII so far.
            var (inTag, quote, outside) = (false, UInt8(0), 0)
            for (at, byte) in bytes.enumerated() {
                if inDeclaration, byte != 0x3C {
                    declared += 1
                    if declared > maxAttributeListBytes { return nil }
                }
                if inTag, byte != 0x3C {
                    if quote != 0 {
                        if byte == quote { quote = 0 }
                    } else if byte == 0x22 || byte == 0x27 {
                        quote = byte
                    } else if byte == 0x3E {
                        inTag = false
                    } else if byte >= 0x80 {
                        outside += 1
                        if outside > maxNameBytesOutsideASCII { return nil }
                    }
                }
                switch byte {
                case 0x3C:
                    (attributes, names) = (0, 0)
                    let next = at + 1 < bytes.count ? bytes[at + 1] : 0
                    (inTag, quote, outside) = (next != 0x21 && next != 0x3F, 0, 0)
                    inDeclaration = bytes[(at + 1)...].starts(with: declaration)
                    if inDeclaration {
                        declarations += 1
                        if declarations > maxAttributeDeclarations { return nil }
                    }
                case 0x3D:
                    attributes += 1
                    if attributes > maxAttributes { return nil }
                case 0x7C:
                    names += 1
                    if names > enumerated { return nil }
                case 0x26: ampersands += 1
                default: break
                }
            }
            return ampersands
        }
    }

    /// The encodings in which a `<`, an `=` and an `&` are the bytes they are in ASCII, and those
    /// bytes are nothing else. XMLParser also reads UTF-7, UTF-16 and EBCDIC, where they are not.
    private static let plainEncodings: Set<String> = [
        "utf-8", "utf8", "us-ascii", "ascii", "latin1", "shift_jis", "euc-jp", "euc-kr", "gbk", "gb2312", "gb18030", "big5",
    ]

    /// Whether the file is in one of them. It is when it does not start as UTF-16, UTF-32 or EBCDIC
    /// start (libxml2 tells those from the first four bytes) and its XML declaration, which only
    /// the very start of a file can be, names one of them or none. A declaration that is not
    /// written as XML has it is refused: what the parser makes of it is not known here.
    static func readsAsASCII(_ data: Data) -> Bool {
        var head = Array(data.prefix(512))[...]
        if head.starts(with: [0xEF, 0xBB, 0xBF]) { head = head.dropFirst(3) }
        let isBlank = { (byte: UInt8) in byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D }
        guard let first = head.first, first == 0x3C || isBlank(first), head.dropFirst().first != 0 else { return false }
        guard head.starts(with: Array("<?xml".utf8)), head.count > 5, isBlank(head[head.startIndex + 5]) else { return true }
        let written = #/
            <\?xml [\x20\t\r\n]+ version [\x20\t\r\n]* = [\x20\t\r\n]* (?: "1\.[0-9]+" | '1\.[0-9]+' )
            (?: [\x20\t\r\n]+ encoding [\x20\t\r\n]* = [\x20\t\r\n]* (?: "([A-Za-z][A-Za-z0-9._\-]*)" | '([A-Za-z][A-Za-z0-9._\-]*)' ) )?
            (?: [\x20\t\r\n]+ standalone [\x20\t\r\n]* = [\x20\t\r\n]* (?: "(?:yes|no)" | '(?:yes|no)' ) )?
            [\x20\t\r\n]* \?>
        /#.matchingSemantics(.unicodeScalar)
        guard let match = String(decoding: head, as: UTF8.self).prefixMatch(of: written) else { return false }
        guard let name = (match.1 ?? match.2)?.lowercased() else { return true }
        return plainEncodings.contains(name) || name.hasPrefix("iso-8859-") || name.hasPrefix("windows-125")
    }

    // MARK: Bytes

    static func isSpace(_ byte: UInt8) -> Bool {
        byte == 0x20 || (0x09...0x0D).contains(byte)
    }

    static func lowered(_ byte: UInt8) -> UInt8 {
        (0x41...0x5A).contains(byte) ? byte | 0x20 : byte
    }

    static func isLetterOrDigit(_ byte: UInt8) -> Bool {
        (0x30...0x39).contains(byte) || (0x61...0x7A).contains(lowered(byte))
    }

    /// A byte of a plain name: a letter, a digit, "-" or "_".
    static func isNameByte(_ byte: UInt8) -> Bool {
        isLetterOrDigit(byte) || byte == 0x2D || byte == 0x5F
    }

    /// Where `word`, given in small letters, ends in `bytes`, in any capitals.
    static func ends(of word: StaticString, in bytes: [UInt8]) -> [Int] {
        let word = word.withUTF8Buffer { Array($0) }
        guard bytes.count >= word.count else { return [] }
        var found: [Int] = []
        for start in 0...(bytes.count - word.count) where lowered(bytes[start]) == word[0] {
            if (1..<word.count).allSatisfy({ lowered(bytes[start + $0]) == word[$0] }) { found.append(start + word.count) }
        }
        return found
    }

    /// Whether a text reads the same a byte at a time as a character at a time. It does not when a
    /// mark of plain ASCII has an accent on it, and is so part of a longer character, nor when it
    /// holds one of the three characters Unicode calls the same as an ASCII one (the Greek question
    /// mark is a ";", the Kelvin sign a "K"). SwiftDraw 0.30.0 reads a stylesheet a character at a
    /// time, and Foundation's scanner, which both versions read a `style` and a `url(...)` with,
    /// searches the same way: `style="mask:url(#m)\u{37E}fill:url(#p)"` is two declarations to both.
    static func readsAsBytes(_ text: String) -> Bool {
        guard text.utf8.contains(where: { $0 >= 0x80 }) else { return true }
        var mark = false
        for scalar in text.unicodeScalars {
            if scalar == "\u{37E}" || scalar == "\u{1FEF}" || scalar == "\u{212A}" { return false }
            if mark {
                let joins: Bool
                switch scalar.properties.generalCategory {
                case .nonspacingMark, .spacingMark, .enclosingMark: joins = true
                default: joins = scalar.properties.isGraphemeExtend || scalar.properties.isJoinControl
                }
                if joins { return false }
            }
            mark = scalar.isASCII && !isLetterOrDigit(UInt8(scalar.value))
        }
        return !text.contains { character in
            character.unicodeScalars.count > 1 && character != "\r\n"
                && character.unicodeScalars.contains { $0.isASCII && !isLetterOrDigit(UInt8($0.value)) }
        }
    }

    /// An id without its white space. SwiftDraw trims an id it reads from a `style`, and takes the
    /// spaces out of a `data:` address before it looks for the id in it: here ids are compared
    /// with none, which takes "a b" for "ab" and counts a little more than is drawn.
    static func bare(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { $0.properties.isWhitespace }) else { return text }
        var result = String.UnicodeScalarView()
        result.append(contentsOf: text.unicodeScalars.lazy.filter { !$0.properties.isWhitespace })
        return String(result)
    }

    /// Whether no run of combining marks in a text is longer than `maxMarksInARow`: as it is
    /// written, with its percent escapes undone, which is how SwiftDraw looks a reference up, and
    /// with its white space taken out first, which is what SwiftDraw does to a `data:` address
    /// (`%C C%81` is a mark there). White space neither counts nor ends a run: ids are compared
    /// without it here (`bare`), so two runs with only a no-break space between them are one.
    /// Three Tibetan vowel signs count, though Unicode calls them no marks: each is two marks to
    /// a normalizer.
    static func marksAreFew(_ text: String) -> Bool {
        func short(_ scalars: String.UnicodeScalarView) -> Bool {
            var run = 0
            for scalar in scalars {
                let value = scalar.value
                if value >= 0x300, scalar.properties.canonicalCombiningClass != .notReordered || value == 0xF73 || value == 0xF75 || value == 0xF81 {
                    run += 1
                    if run > maxMarksInARow { return false }
                } else if value < 0x80 ? !isSpace(UInt8(value)) : !scalar.properties.isWhitespace {
                    run = 0
                }
            }
            return true
        }
        guard text.utf8.contains(where: { $0 == 0x25 || $0 >= 0x80 }) else { return true }
        guard short(text.unicodeScalars) else { return false }
        guard text.utf8.contains(0x25) else { return true }
        let bytes = Array(text.utf8)
        return short(String(decoding: unescaped(bytes), as: UTF8.self).unicodeScalars)
            && short(String(decoding: unescaped(bytes.filter { !isSpace($0) }), as: UTF8.self).unicodeScalars)
    }

    /// The size of an `<svg>` written in its `style`: SwiftDraw 0.29.0 traps on one that does not
    /// fit an Int. `SVGSafetyCheck` holds the three attributes to this, and it is its rule.
    static func sizeFits(_ value: String) -> Bool {
        let value = value.lowercased()
        return !value.contains("nan") && !value.contains("inf") && !value.contains("0x")
            && value.matches(of: /[0-9.]+(e[-+]?[0-9]+)?/).allSatisfy { abs(Double($0.0) ?? .infinity) < 10_000_000 }
    }

    /// Path data with something after a closepath that names no command, from which SwiftDraw
    /// never returns. `SVGSafetyCheck` holds a `d` attribute to this, and it is its rule: here it
    /// holds for a `d` written in a `style` too, and for the `path` of a text path.
    static func endsItsClosepaths(_ bytes: ArraySlice<UInt8>) -> Bool {
        var closed = false
        for byte in bytes {
            if byte == 0x5A || byte == 0x7A {
                closed = true
            } else if closed, !isSpace(byte) {
                guard "MmLlHhVvCcSsQqTtAa".utf8.contains(byte) else { return false }
                closed = false
            }
        }
        return true
    }

    // MARK: Pictures

    /// The picture a `data:` address holds: its pixels and its parts (the frames of a GIF, the pages
    /// of a TIFF), none of either when the address holds nothing to decode, and nil when it cannot
    /// be told what SwiftDraw would take from it. SwiftDraw takes tabs, line
    /// feeds and spaces out of such an address, decodes what follows its "base64," and hands that
    /// to UIImage, which goes by the bytes and not by the kind the address names. Here every white
    /// space is taken out, the marker is found in any capitals and whatever base64 has not is
    /// passed over, which reads a picture wherever SwiftDraw does. An address with two markers is
    /// refused, and so is a picture of more parts than `maxPicturesInOne` or one whose size its
    /// file does not say. So are bytes ImageIO finds no picture in: on a Mac SwiftDraw hands them
    /// to NSImage, which draws an SVG as well, and one of 20,000 by 20,000, 369 bytes of address,
    /// took 1.1 GB. The largest part counts.
    static func picture(in address: ArraySlice<UInt8>) -> (pixels: Int, parts: Int)? {
        let bytes = address.filter { !isSpace($0) }
        let markers = ends(of: "base64,", in: bytes)
        guard let start = markers.first else { return (0, 0) }
        guard markers.count == 1 else { return nil }
        guard let data = Data(base64Encoded: Data(bytes[start...]), options: .ignoreUnknownCharacters), !data.isEmpty else { return (0, 0) }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let parts = CGImageSourceGetCount(source)
        guard parts >= 1, parts <= maxPicturesInOne else { return nil }
        var most = 0
        for part in 0..<parts {
            guard let properties = CGImageSourceCopyPropertiesAtIndex(source, part, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
            most = max(most, min(max(width, 0), 1 << 24) * min(max(height, 0), 1 << 24))
        }
        return (most, parts)
    }

    // MARK: References

    /// The stretches of `bytes` a `url(...)` might be naming an id with: what follows a "#" that has
    /// a "(" before it and no ")" between, up to the next ")". SwiftDraw's scanner takes "url" in
    /// any capitals and any white space before the bracket, so neither is asked for. Nil when there
    /// are more of them, or they run over each other further, than any real file's do.
    static func urlPieces(in bytes: ArraySlice<UInt8>) -> [ArraySlice<UInt8>]? {
        var pieces: [ArraySlice<UInt8>] = []
        var starts: [Int] = []
        var armed = false
        var room = 4 * bytes.count + 65_536
        for index in bytes.indices {
            switch bytes[index] {
            case 0x28:
                armed = true
            case 0x29:
                armed = false
                for start in starts {
                    room -= index - start
                    pieces.append(bytes[start..<index])
                }
                starts.removeAll(keepingCapacity: true)
                if room < 0 || pieces.count > maxReferences { return nil }
            case 0x23 where armed:
                starts.append(index + 1)
                armed = false
            default:
                break
            }
        }
        for start in starts {
            room -= bytes.endIndex - start
            pieces.append(bytes[start...])
        }
        return room < 0 || pieces.count > maxReferences ? nil : pieces
    }

    /// Every id a stretch might be naming, each without its white space (`bare`). SwiftDraw takes
    /// a reference as a URL and looks up its fragment with the percent escapes undone, after taking
    /// a pair of quotes off: so `url( '#a' )`, `#%61` and `x#a` all name "a".
    static func names(for piece: ArraySlice<UInt8>) -> Set<String> {
        var forms: Set<String> = []
        func add(_ text: String) {
            forms.insert(bare(text))
            if text.utf8.contains(0x25) { forms.insert(bare(String(decoding: unescaped(Array(text.utf8)), as: UTF8.self))) }
        }
        let text = String(decoding: piece, as: UTF8.self)
        add(text)
        // Without the quote that closes it,
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let last = trimmed.unicodeScalars.last, last == "'" || last == "\"" {
            add(String(trimmed.dropLast()))
        }
        // and as `SVGSafetyCheck` reads one: up to the first white space or quote.
        var token = String.UnicodeScalarView()
        token.append(contentsOf: text.unicodeScalars.prefix { !$0.properties.isWhitespace && $0 != "'" && $0 != "\"" })
        add(String(token))
        forms.remove("")
        return forms
    }

    /// Percent escapes undone where they are escapes, the rest left as written.
    private static func unescaped(_ bytes: [UInt8]) -> [UInt8] {
        func digit(_ byte: UInt8) -> UInt8? {
            switch lowered(byte) {
            case 0x30...0x39: return byte - 0x30
            case 0x61...0x66: return lowered(byte) - 0x61 + 10
            default: return nil
            }
        }
        var result: [UInt8] = []
        var index = 0
        while index < bytes.count {
            if bytes[index] == 0x25, index + 2 < bytes.count, let high = digit(bytes[index + 1]), let low = digit(bytes[index + 2]) {
                result.append(high << 4 | low)
                index += 3
            } else {
                result.append(bytes[index])
                index += 1
            }
        }
        return result
    }

    // MARK: Style text

    /// A stylesheet as each SwiftDraw reads it once its comments are out: 0.29.0 takes out
    /// everything from a line's first "/*" to its last "*/", 0.30.0 each comment by itself. The
    /// patterns are theirs.
    static func readings(of text: String) -> [String] {
        guard text.contains("/*") else { return [text] }
        return [#"\/\*.*\*\/"#, #"/\*[\s\S]*?(?:\*/|$)"#].map { pattern in
            (try? NSRegularExpression(pattern: pattern, options: .caseInsensitive))?.stringByReplacingMatches(
                in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: ""
            ) ?? text
        }
    }

    /// Whether SwiftDraw 0.29.0 gets through a stylesheet's comments in `maxCommentScan`. Its
    /// pattern takes out everything from a "/*" to the last "*/" of the line. Where the line has
    /// none after a "/*", it reads from there to the line's end, gives up and starts again at the
    /// next "/*". A line ends for the pattern at any of Unicode's seven line ends: a match is not
    /// taken across one here, and what a start reads is counted to the next of the two every
    /// engine knows.
    static func commentsScanQuickly(_ bytes: [UInt8]) -> Bool {
        func mayEnd(at index: Int) -> Bool {
            let byte = bytes[index]
            if (0x0A...0x0D).contains(byte) { return true }
            if byte == 0xC2 { return index + 1 < bytes.count && bytes[index + 1] == 0x85 }
            return byte == 0xE2 && index + 2 < bytes.count && bytes[index + 1] == 0x80 && bytes[index + 2] | 1 == 0xA9
        }
        var scanned = 0
        var sure = -1
        var start = 0
        while start < bytes.count {
            var end = start
            while end < bytes.count, !mayEnd(at: end) { end += 1 }
            if sure < end {
                sure = end
                while sure < bytes.count, bytes[sure] != 0x0A, bytes[sure] != 0x0D { sure += 1 }
            }
            var lastClose = -1
            var index = end - 2
            while index >= start {
                if bytes[index] == 0x2A, bytes[index + 1] == 0x2F {
                    lastClose = index
                    break
                }
                index -= 1
            }
            var taken = start
            index = start
            while index < end - 1 {
                if bytes[index] == 0x2F, bytes[index + 1] == 0x2A, index >= taken {
                    scanned += sure - index
                    if scanned > maxCommentScan { return false }
                    if lastClose >= index + 2 { taken = lastClose + 2 }
                }
                index += 1
            }
            start = end + 1
        }
        return true
    }

    /// Whether no quoted run and no bracketed run of a style text holds a ";", a brace or a line
    /// end, and each is closed: a round bracket by a round one and a square one by a square one,
    /// with no bracket inside a bracket. SwiftDraw 0.29.0 ends a round bracket at the next ")"
    /// and a quote at the next quote like it, and a square one is a letter to it; 0.30.0 nests
    /// both kinds as one. In a text that passes they read alike, and a value ends at the next ";"
    /// or "}". A square one is let through because a stylesheet has them in its selectors
    /// (`[data-frame]{...}`), beside a list of dashes or a font.
    static func isInert(_ bytes: [UInt8]) -> Bool {
        var quote: UInt8?
        var closer: UInt8?
        for byte in bytes {
            let breaks = byte == 0x3B || byte == 0x7B || byte == 0x7D || byte == 0x0A || byte == 0x0D
            let round = byte == 0x28 || byte == 0x29
            if let open = quote {
                if byte == open { quote = nil } else if breaks || round { return false }
            } else if byte == 0x27 || byte == 0x22 {
                quote = byte
            } else if let close = closer {
                if byte == close { closer = nil } else if breaks || round || byte == 0x5B || byte == 0x5D { return false }
            } else if byte == 0x28 {
                closer = 0x29
            } else if byte == 0x5B {
                closer = 0x5D
            } else if round || byte == 0x5D {
                return false
            }
        }
        return quote == nil && closer == nil
    }

    /// Whether each backslash of a stylesheet is the one a design tool writes for a class it names
    /// by a UUID: the CSS escape of the digit the name begins with (".\38 0eccfd4-...", where
    /// "\38 " is an 8). Neither SwiftDraw reads it as a digit. To 0.29.0 a backslash is a
    /// character like any other, and a name with a space in it is no element's class. 0.30.0 takes
    /// the character after a backslash for no mark, and here that is always the "3", which is no
    /// mark to any of its readers: it reads the sheet as it reads the same sheet with the
    /// backslashes taken out. That sheet's rule can apply there (".\38 rect" is a "rect" inside a
    /// class "38" to 0.30.0), and it is counted here as the rule without its backslash is. So
    /// nothing ends elsewhere than it ends here.
    ///
    /// The escape is let through in that one place: outside every pair of braces, in a sheet whose
    /// braces come in pairs and whose quotes and brackets hold nothing odd, so that both SwiftDraws
    /// read "outside" as it is counted here.
    static func escapesOnlyLeadingDigits(_ bytes: [UInt8]) -> Bool {
        guard isInert(bytes) else { return false }
        var depth = 0
        var names = 0  // where the names of the rule at hand begin
        for (index, byte) in bytes.enumerated() {
            switch byte {
            case 0x7B:
                guard depth > 0 || escapesLeadingDigits(inNames: bytes[names..<index]) else { return false }
                depth += 1
            case 0x7D:
                guard depth > 0 else { return false }
                depth -= 1
                names = index + 1
            case 0x5C where depth > 0:
                return false
            default:
                break
            }
        }
        return depth == 0 && !bytes[names...].contains(0x5C)
    }

    /// Whether a rule's list of names, when it holds a backslash, is plain names and nothing else
    /// (letters, digits, "-", "_", ".", "," and white space), each backslash in "\3", a digit, one
    /// space and a byte of a name, right after the "." that begins a name of the list.
    private static func escapesLeadingDigits(inNames names: ArraySlice<UInt8>) -> Bool {
        guard names.contains(0x5C) else { return true }
        for (index, byte) in zip(names.indices, names) {
            if byte == 0x5C {
                guard index > names.startIndex, names[index - 1] == 0x2E, index + 4 < names.endIndex,
                      names[index + 1] == 0x33, (0x30...0x39).contains(names[index + 2]),
                      names[index + 3] == 0x20, isNameByte(names[index + 4]) else { return false }
                let before = names[..<(index - 1)].last { !isSpace($0) }
                guard before == nil || before == 0x2C else { return false }
            } else if !isNameByte(byte), !isSpace(byte), byte != 0x2E, byte != 0x2C {
                return false
            }
        }
        return true
    }

    /// Whether a style text, a stylesheet's or a `style` attribute's, is one both SwiftDraws read
    /// as it is written here: no backslash but the escape of a digit that begins a class name in a
    /// stylesheet (0.30.0 takes an escaped mark for no mark), no embedded font (they would reach
    /// SwiftDraw's WOFF parsers, in whatever capitals the rule is written), no font list longer
    /// than `maxFontNames`, and no list of dashes (`isNoDashes`): whatever follows a "dasharray",
    /// in a selector too, is a colon and "none", to the next ";", and in a stylesheet to the next
    /// "}" as well, which is where a declaration ends.
    static func isPlainStyle(_ bytes: [UInt8], endsAtBrace: Bool) -> Bool {
        guard !bytes.contains(0x5C) || (endsAtBrace && escapesOnlyLeadingDigits(bytes)),
              ends(of: "font-face", in: bytes).isEmpty else { return false }
        let lists = ends(of: "font-family", in: bytes)
        let dashes = ends(of: "dasharray", in: bytes)
        guard !lists.isEmpty || !dashes.isEmpty else { return true }
        guard isInert(bytes) else { return false }
        for start in dashes {
            let rest = bytes[start...].drop(while: isSpace)
            guard rest.first == 0x3A, isNoDashes(rest.dropFirst().prefix { $0 != 0x3B && !(endsAtBrace && $0 == 0x7D) }) else { return false }
        }
        var upcoming = lists[...]
        var counting = false
        var commas = 0
        for (index, byte) in bytes.enumerated() {
            if index == upcoming.first {
                counting = true
                upcoming = upcoming.dropFirst()
            }
            if byte == 0x3B || (endsAtBrace && byte == 0x7D) {
                (counting, commas) = (false, 0)
            } else if counting, byte == 0x2C {
                commas += 1
                if commas >= maxFontNames { return false }
            }
        }
        return true
    }

    /// Whether a `stroke-dasharray` is "none", in any capitals, with white space round it.
    /// SwiftDraw 0.30.0 hands any other list, with its offset, to Core Graphics, which cuts the
    /// whole outline into dashes whether or not it is in view: dashes of 0.05 along a line in a
    /// drawing scaled up took 927 MB, and a dash of no length, or an offset of 3e38, did not
    /// return.
    // ponytail: what a list costs is the outline's length over the list's, in the units the
    // drawing ends up in, and neither is known here. Count both to let a real dashed line draw.
    static func isNoDashes(_ value: ArraySlice<UInt8>) -> Bool {
        var value = value.drop(while: isSpace)
        while let last = value.last, isSpace(last) { value = value.dropLast() }
        return value.map(lowered) == Array("none".utf8)
    }

    /// A quote or a round bracket that opens: where SwiftDraw 0.29.0's scanner stops in a value
    /// (`maxScannerStops`). Every quote is counted, which counts a pair twice.
    static func isScannerStop(_ byte: UInt8) -> Bool {
        byte == 0x22 || byte == 0x27 || byte == 0x28
    }

    /// The declarations of a rule or a `style` attribute: cut at each ";" and each line end, which
    /// is where 0.29.0 ends a value.
    private static func declarations(in bytes: ArraySlice<UInt8>) -> [ArraySlice<UInt8>] {
        bytes.split(omittingEmptySubsequences: true) { $0 == 0x3B || $0 == 0x0A || $0 == 0x0D }.filter { !$0.allSatisfy(isSpace) }
    }

    /// Whether every declaration is a mask or a clip path: the two references that nothing under
    /// their element inherits. Anything else is counted as a paint, which everything under it draws
    /// again.
    static func namesOnlyClips(_ bytes: ArraySlice<UInt8>) -> Bool {
        declarations(in: bytes).allSatisfy { declaration in
            guard let colon = declaration.firstIndex(of: 0x3A) else { return false }
            let name = String(decoding: declaration[..<colon].map(lowered), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            return name == "mask" || name == "clip-path"
        }
    }

    /// Whether SwiftDraw 0.29.0 stays inside a rule as it reads the rule's declarations. It reads a
    /// name up to the next ":" wherever that is: after a declaration with no colon, or after ";;",
    /// it reads on past the "}" and hands the next rule's declarations to this rule's selector.
    static func keysStayInside(_ body: ArraySlice<UInt8>) -> Bool {
        var rest = body.drop(while: isSpace)
        while !rest.isEmpty {
            guard let colon = rest.firstIndex(of: 0x3A) else { return false }
            // The value ends at the next ";" or line end, and one ";" after it is passed over.
            rest = rest[(colon + 1)...].drop(while: isSpace).drop { $0 != 0x3B && $0 != 0x0A }.drop(while: isSpace)
            if rest.first == 0x3B { rest = rest.dropFirst() }
            rest = rest.drop(while: isSpace)
        }
        return true
    }

    // MARK: Path data

    /// What a path's closepaths cost: the bytes back to the move before each (SwiftDraw looks for
    /// that move again for whatever follows a closepath, a segment at a time, and a segment is a
    /// byte at least), and the squares of the runs of closepaths.
    static func closeCost(of bytes: ArraySlice<UInt8>) -> (walked: Int, runs: Int) {
        var walked = 0
        var runs = 0
        var run = 0
        var sinceMove = 0
        for byte in bytes {
            sinceMove += 1
            switch byte {
            case 0x4D, 0x6D:
                runs += run * run
                (run, sinceMove) = (0, 0)
            case 0x5A, 0x7A:
                walked += sinceMove
                run += 1
            default:
                // Only what can be a command or a number ends a run: the scanner passes over the rest.
                guard isLetterOrDigit(byte) || byte == 0x2E || byte == 0x2D || byte == 0x2B else { break }
                runs += run * run
                run = 0
            }
        }
        return (walked, runs + run * run)
    }
}

/// One selector of a rule that applies a reference: a class, an id or an element's name, plain.
/// Both SwiftDraws read those alike. Anything else 0.29.0 takes for a name with marks in it and
/// 0.30.0 for a full CSS selector, and a rule under such a selector is refused.
private nonisolated enum Pick: Hashable {
    case tag(String), cls(String), id(String)

    init?(_ selector: ArraySlice<UInt8>) {
        var name = selector.drop(while: RemediaSVGGate.isSpace)
        while let last = name.last, RemediaSVGGate.isSpace(last) { name = name.dropLast() }
        let mark = name.first
        if mark == 0x2E || mark == 0x23 { name = name.dropFirst() }
        guard !name.isEmpty, name.allSatisfy(RemediaSVGGate.isNameByte) else { return nil }
        let text = String(decoding: name.map(RemediaSVGGate.lowered), as: UTF8.self)
        self = mark == 0x2E ? .cls(text) : mark == 0x23 ? .id(text) : .tag(text)
    }
}

private nonisolated final class Reader: NSObject, XMLParserDelegate {
    private typealias Size = (elements: Int, height: Int)

    /// What an element's attributes come to, those written in its `style` among them.
    private struct Read {
        var bytes = 0
        var walked = 0
        var runs = 0
        var moreClasses = 0
        var ids: [String] = []
        var classes: [UInt8] = []
        var links: [ArraySlice<UInt8>] = []
        var paints: [ArraySlice<UInt8>] = []
        var others: [ArraySlice<UInt8>] = []
    }

    private struct Element {
        let tag: String
        let ids: [String]
        let classes: [UInt8]
        let parent: Int
        /// How many times over SwiftDraw does it (`cost`, where it stands).
        let times: Int
        /// The scope its references are counted in, and how deep in it they start.
        let scope: Int
        let depth: Int
        /// Whether it takes no paint from above: SwiftDraw draws what is in a pattern or a mask
        /// from a state of its own, and never paints what is in a gradient, a clip path or a filter.
        let fresh: Bool
        /// What it names, as written: by a link, by a paint that everything under it draws again,
        /// and by a mask or a clip path.
        let links: [ArraySlice<UInt8>]
        let paints: [ArraySlice<UInt8>]
        let others: [ArraySlice<UInt8>]
        /// The ids its stylesheet rules name, and how many references those rules make in all.
        var ruledPaints: [String] = []
        var ruledOthers: [String] = []
        var ruledLookups = 0
    }

    /// What a reference to an id brings in: the weight of its element's own attributes, and the
    /// elements under it down to the next id.
    private struct Scope {
        var elements = 0
        var height = 0
        var children: [(scope: Int, depth: Int)] = []
        var edges: [(id: String, depth: Int)] = []
        var products: [(link: String, paint: String, depth: Int)] = []
    }

    private struct Rule {
        let pick: Pick
        let targets: [String]
        /// Its references as written, those that name nothing among them.
        let lookups: Int
        let onlyClips: Bool
    }

    /// As SwiftDraw spells them: an element it does not know by name is no pattern to it.
    private static let fresh: Set<String> = ["pattern", "mask", "clipPath", "linearGradient", "radialGradient", "filter"]
    /// What SwiftDraw reads from a `style` as it reads an attribute, besides what is painted,
    private static let readInStyle: Set<String> = [
        "id", "class", "d", "path", "points", "href", "transform", "gradienttransform", "patterntransform",
    ]
    /// and the size of an `<svg>`.
    private static let sizeInStyle: Set<String> = ["width", "height", "viewbox"]
    /// What SwiftDraw 0.30.0 newly draws and is refused whole, by its name in any capitals and in
    /// any namespace. A text path stops it on a path with a number it cannot place. A marker is
    /// drawn again at each vertex of each path that names it, and nothing here counts vertices.
    /// A pattern's tile is drawn as often as it fits the shape, in the units the drawing ends up
    /// in: one 1e-39 wide under a rotation did not return.
    // ponytail: a pattern is refused whatever its tile. Hold the tile's size against the shape's
    // box, with every transform above both, to let one draw; count a path's vertices for a marker.
    private static let refusedElements: Set<String> = ["textpath", "marker", "pattern"]
    /// What SwiftDraw keeps in lists that it goes through for each reference to one of them.
    private static let listed: Set<String> = [
        "pattern", "lineargradient", "radialgradient", "mask", "clippath", "filter", "marker", "symbol",
    ]

    /// The `&` in the file (`scan`), and what the DOCTYPE has declared.
    private let ampersands: Int
    private var (entities, attributeDeclarations, defaultBytes, prefixes) = (0, 0, 0, 0)
    /// The bytes of defaults the DOCTYPE gives an element of each name, and those given so far.
    private var defaults: [String: Int] = [:]
    private var defaulted = 0
    private var stopped = false
    private var elements: [Element] = []
    private var scopes = [Scope()]
    /// SwiftDraw looks an id up among the masks, the clip paths, the patterns and so on, so the
    /// same id on two kinds of element is two things a reference can mean. Every one is kept,
    /// under the id without its white space (`bare`).
    private var named: [String: [Int]] = [:]
    private var listedCount = 0
    private var declarations = 0
    private var open: [(scope: Int, depth: Int, element: Int)] = [(0, 0, -1)]
    private var depth = 0
    private var weight = 0
    private var references = 0
    private var pointsBytes = 0
    /// The bytes of the stretches found so far (`maxPieceBytes`), the bytes of the attributes read
    /// so far, each as often as SwiftDraw reads it (`maxReadBytes`), and the pixels of the pictures
    /// in the file's addresses (`maxPicturePixels`).
    private var pieceBytes = 0
    private var readBytes = 0
    private var pictured = 0
    /// The pictures and frames in the file's addresses (`maxPictures`), the quotes and brackets
    /// SwiftDraw's scanner stops at (`maxScannerStops`), and the white space in the file's texts
    /// (`spacesAUnit`).
    private var pictures = 0
    private var stops = 0
    private var spaces = 0
    /// How long the text of each open element is that SwiftDraw keeps the text of, under what
    /// stands outside them all, in UTF-16 units, and how many units it has copied (`maxCopiedText`).
    private var texts = [0]
    private var copied = 0
    private var svgDepth = 0
    private var textDepth = 0
    private var textCharacters = 0
    /// The text of the `<style>` being read, and of those read.
    private var sheet: String?
    private var sheets: [String] = []
    private var resolved: [[UInt8]: [String]] = [:]
    private var measured: [Size?] = []
    private var sizes: [String: Size] = [:]
    private var visiting: Set<Int> = []

    private static func local(_ name: String) -> String {
        (name.split(separator: ":").last.map(String.init) ?? name).lowercased()
    }

    /// Whether SwiftDraw reads an element of that namespace. 0.29.0 passes over any other and
    /// draws what is in it as if it stood one level up, and 0.30.0 draws nothing of it.
    private static func isRead(_ namespace: String?) -> Bool {
        (namespace ?? "").isEmpty || namespace == "http://www.w3.org/2000/svg"
    }

    /// The stretches of `bytes` a `url(...)` might name an id with (`urlPieces`), counted for the
    /// file. Nil as that is, and when the file's stretches come to more than `maxPieceBytes`.
    private func stretches(in bytes: ArraySlice<UInt8>) -> [ArraySlice<UInt8>]? {
        guard let found = RemediaSVGGate.urlPieces(in: bytes) else { return nil }
        pieceBytes += found.reduce(0) { $0 + $1.count }
        return pieceBytes <= RemediaSVGGate.maxPieceBytes ? found : nil
    }

    /// SwiftDraw 0.29.0 does everything in a nested `<svg>` twice, and in one inside that four
    /// times: 2,000 shapes eight deep take five seconds and half a gigabyte.
    private var cost: Int {
        1 << min(max(svgDepth - 1, 0), 20)
    }

    /// Reads one attribute, or one declaration of a `style` that SwiftDraw reads as an attribute.
    /// False when the file is to be refused for it.
    private func take(_ name: String, _ text: ArraySlice<UInt8>, into read: inout Read) -> Bool {
        // `SVGSafetyCheck` looks for references in every attribute, whatever SwiftDraw reads it
        // for, and keeps 460 bytes for each it finds: 590,000 of them in a `d` took it 280 MB.
        var pieces: [ArraySlice<UInt8>] = []
        if name != "style", text.contains(0x23) {
            guard let found = stretches(in: text) else { return false }
            pieces = found
        }
        switch name {
        case "id":
            let limit = text.contains(where: { $0 >= 0x80 }) ? RemediaSVGGate.maxIDBytesOutsideASCII : RemediaSVGGate.maxIDBytes
            guard text.count <= limit else { return false }
            read.ids.append(String(decoding: text, as: UTF8.self))
        case "class":
            read.classes += [0x20] + text.map(RemediaSVGGate.lowered)
            // A class ends at white space: 0.30.0 takes any of Unicode's, so at any character
            // that is not ASCII a class may end too.
            read.moreClasses += text.count(where: { RemediaSVGGate.isSpace($0) || $0 >= 0xC0 })
        case "transform", "gradienttransform", "patterntransform":
            read.bytes += text.count * (RemediaSVGGate.bytesAUnit / RemediaSVGGate.transformBytesAUnit - 1)
        case "d", "path":
            guard RemediaSVGGate.endsItsClosepaths(text) else { return false }
            let closes = RemediaSVGGate.closeCost(of: text)
            (read.walked, read.runs) = (read.walked + closes.walked, read.runs + closes.runs)
        case "points":
            pointsBytes += cost * text.count
        case "stroke-dasharray":
            guard RemediaSVGGate.isNoDashes(text) else { return false }
        case "font-family":
            stops += cost * text.count(where: RemediaSVGGate.isScannerStop)
            guard text.count(where: { $0 == 0x2C }) < RemediaSVGGate.maxFontNames, stops <= RemediaSVGGate.maxScannerStops else { return false }
        case "href":
            if let mark = text.firstIndex(of: 0x23) { read.links.append(text[(mark + 1)...]) }
            guard let picture = RemediaSVGGate.picture(in: text) else { return false }
            pictured += cost * min(picture.pixels, RemediaSVGGate.maxPicturePixels + 1)
            pictures += cost * picture.parts
            guard pictured <= RemediaSVGGate.maxPicturePixels, pictures <= RemediaSVGGate.maxPictures else { return false }
        case "style":
            break
        case "mask", "clip-path":
            read.others += pieces
            return true
        default:
            read.paints += pieces
            return true
        }
        // In an attribute that is read for something else they name nothing, and are counted.
        references += pieces.count
        return true
    }

    init(ampersands: Int) {
        self.ampersands = ampersands
    }

    /// Told to stop inside what an entity holds, XMLParser goes on to that entity's end, and a
    /// start that was not read would be followed by its end: nothing is read after a stop.
    private func stop(_ parser: XMLParser) {
        stopped = true
        parser.abortParsing()
    }

    /// An entity is plain text: an element in one is told to the delegate each time the entity is
    /// used (3,000 shapes used 3,000 times are nine million), and an entity that names another
    /// grows with each level.
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) {
        entities += 1
        let text = (value ?? "").utf8
        guard entities <= RemediaSVGGate.maxEntities, ampersands <= RemediaSVGGate.maxReferencesToEntities,
              text.count * ampersands <= RemediaSVGGate.maxEntityBytes,
              !text.contains(where: { $0 == 0x26 || $0 == 0x3C }) else { return stop(parser) }
    }

    /// A default arrives with its entities already written out: one that still holds an `&` is
    /// not counted on.
    func parser(_ parser: XMLParser, foundAttributeDeclarationWithName attributeName: String, forElement elementName: String, type: String?, defaultValue: String?) {
        attributeDeclarations += 1
        let value = (defaultValue ?? "").utf8
        defaultBytes += value.count
        defaults[Self.local(elementName), default: 0] += value.count
        guard attributeDeclarations <= RemediaSVGGate.maxAttributeDeclarations, defaultBytes <= RemediaSVGGate.maxDefaultBytes,
              !value.contains(0x26) else { return stop(parser) }
    }

    /// A namespace declaration is one more attribute to `SVGSafetyCheck`, whose parser is told
    /// nothing of namespaces: it looks for references there as anywhere, and 595,000 in one took
    /// it three seconds and 280 MB. So they are counted. And SwiftDraw asks of each element
    /// whether its namespace is one it reads, at the element's start and at its end, and Swift
    /// hashes the whole address each time: one of a megabyte over 19,000 elements took 0.29.0
    /// twenty seconds. So an address is held as an id is.
    func parser(_ parser: XMLParser, didStartMappingPrefix prefix: String, toURI namespaceURI: String) {
        prefixes += 1
        guard !stopped else { return }
        let address = Array(namespaceURI.utf8)
        let limit = address.contains(where: { $0 >= 0x80 }) ? RemediaSVGGate.maxIDBytesOutsideASCII : RemediaSVGGate.maxIDBytes
        guard prefixes <= RemediaSVGGate.maxPrefixes, address.count <= limit,
              RemediaSVGGate.marksAreFew(prefix), RemediaSVGGate.marksAreFew(namespaceURI),
              let pieces = stretches(in: address[...]) else { return stop(parser) }
        references += pieces.count
        if references > RemediaSVGGate.maxReferences { stop(parser) }
    }

    func parser(_ parser: XMLParser, didEndMappingPrefix prefix: String) {
        prefixes -= 1
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        guard !stopped else { return }
        depth += 1
        // An element inside a <style>: SwiftDraw reads the text around it as one sheet.
        guard depth <= RemediaSVGGate.maxDepth, sheet == nil else { return stop(parser) }
        // Before anything is compared or hashed. A prefix that nothing declares is only here.
        guard RemediaSVGGate.marksAreFew(elementName), RemediaSVGGate.marksAreFew(qualifiedName ?? ""),
              RemediaSVGGate.marksAreFew(namespaceURI ?? "") else { return stop(parser) }
        let tag = Self.local(elementName)
        guard !Self.refusedElements.contains(tag) else { return stop(parser) }
        defaulted += defaults[tag] ?? 0
        guard defaulted <= RemediaSVGGate.maxDefaultedBytes else { return stop(parser) }
        if tag == "svg" { svgDepth += 1 }
        guard svgDepth <= RemediaSVGGate.maxNestedDrawings else { return stop(parser) }
        let known = Self.isRead(namespaceURI)

        var read = Read()
        var written = 0
        for (key, value) in attributes {
            guard RemediaSVGGate.marksAreFew(key), RemediaSVGGate.marksAreFew(value) else { return stop(parser) }
            let text = Array(value.utf8)
            let name = Self.local(key)
            written += key.utf8.count + text.count
            // `SVGSafetyCheck` reads these three of an `<svg>`, whatever their length.
            if tag == "svg", Self.sizeInStyle.contains(name), text.count > RemediaSVGGate.maxSizeBytes { return stop(parser) }
            guard RemediaSVGGate.readsAsBytes(value), take(name, text[...], into: &read) else { return stop(parser) }
            guard name == "style" else { continue }
            guard RemediaSVGGate.isPlainStyle(text, endsAtBrace: false),
                  let pieces = stretches(in: text[...]) else { return stop(parser) }
            if RemediaSVGGate.namesOnlyClips(text[...]) { read.others += pieces } else { read.paints += pieces }
            declarations += cost * (text.count(where: { $0 == 0x3B }) + 1)
            stops += cost * text.count(where: RemediaSVGGate.isScannerStop)
            guard declarations <= RemediaSVGGate.maxDeclarations, stops <= RemediaSVGGate.maxScannerStops else { return stop(parser) }
            // SwiftDraw looks an attribute up in the `style` first: `style="id:a"` names the element.
            for declaration in text.split(separator: 0x3B) {
                guard let colon = declaration.firstIndex(of: 0x3A) else { continue }
                let written = String(decoding: declaration[..<colon].map(RemediaSVGGate.lowered), as: UTF8.self)
                let name = written.trimmingCharacters(in: .whitespacesAndNewlines)
                let value = declaration[(colon + 1)...]
                if tag == "svg", Self.sizeInStyle.contains(name) {
                    guard value.count <= RemediaSVGGate.maxSizeBytes,
                          RemediaSVGGate.sizeFits(String(decoding: value, as: UTF8.self)) else { return stop(parser) }
                }
                guard Self.readInStyle.contains(name) else { continue }
                guard take(name, value, into: &read) else { return stop(parser) }
            }
        }
        read.bytes += written
        readBytes += cost * written
        let extra = read.bytes / RemediaSVGGate.bytesAUnit + read.walked / RemediaSVGGate.walkedAUnit
            + read.runs / RemediaSVGGate.runSquaresAUnit + read.moreClasses / RemediaSVGGate.classesAUnit
        if Self.listed.contains(tag) { listedCount += 1 }
        weight += cost * (1 + extra)
        references += read.links.count + read.paints.count + read.others.count
        guard weight <= RemediaSVGGate.maxExpandedElements, references <= RemediaSVGGate.maxReferences,
              pointsBytes <= RemediaSVGGate.maxPointsBytes, readBytes <= RemediaSVGGate.maxReadBytes else { return stop(parser) }

        // The element counts where it stands, and what its attributes weigh counts with what is
        // under it, so that a link to it brings both.
        let outer = open[open.count - 1]
        scopes[outer.scope].elements += cost
        scopes[outer.scope].height = max(scopes[outer.scope].height, depth - outer.depth)
        var (scope, scopeDepth) = (outer.scope, outer.depth)
        if !read.ids.isEmpty {
            scopes.append(Scope())
            (scope, scopeDepth) = (scopes.count - 1, depth)
            scopes[outer.scope].children.append((scope, depth - outer.depth))
            for id in Set(read.ids.map(RemediaSVGGate.bare)) {
                named[id, default: []].append(scope)
            }
        }
        scopes[scope].elements += cost * extra
        elements.append(Element(
            tag: tag, ids: read.ids, classes: read.classes, parent: outer.element, times: cost, scope: scope, depth: depth - scopeDepth + 1,
            fresh: known && Self.fresh.contains(elementName), links: read.links, paints: read.paints, others: read.others
        ))
        open.append((scope, scopeDepth, elements.count - 1))
        if known { texts.append(0) }
        if tag == "text" {
            if textDepth == 0 { textCharacters = 0 }
            textDepth += 1
        }
        if tag == "style" { sheet = "" }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName: String?) {
        guard !stopped else { return }
        let tag = Self.local(elementName)
        if tag == "svg" { svgDepth -= 1 }
        if tag == "text" { textDepth -= 1 }
        if let text = sheet {
            // A sheet is read as often as the drawing it stands in.
            sheets.append(contentsOf: repeatElement(text, count: cost))
            sheet = nil
        }
        if Self.isRead(namespaceURI), texts.count > 1 { texts.removeLast() }
        depth -= 1
        open.removeLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        read(string, from: parser)
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        read(String(decoding: CDATABlock, as: UTF8.self), from: parser)
    }

    private func read(_ string: String, from parser: XMLParser) {
        guard !stopped else { return }
        sheet?.append(string)
        // SwiftDraw 0.29.0 adds a run to the text of the innermost element it reads, by copying both.
        texts[texts.count - 1] += string.utf16.count
        copied += texts[texts.count - 1]
        guard copied <= RemediaSVGGate.maxCopiedText else { return stop(parser) }
        guard textDepth > 0 else { return }
        // White space draws nothing, and is kept and gone through all the same (`spacesAUnit`).
        let characters = string.utf16.count(where: { !($0 == 0x20 || (0x09...0x0D).contains($0)) })
        let before = spaces / RemediaSVGGate.spacesAUnit
        spaces += (string.utf16.count - characters) * cost
        let drawn = (characters + (RemediaSVGGate.unitsOutsideASCII - 1) * string.utf16.count(where: { $0 >= 0x80 })) * cost
            + spaces / RemediaSVGGate.spacesAUnit - before
        textCharacters += characters
        weight += drawn
        scopes[open[open.count - 1].scope].elements += drawn
        if textCharacters > RemediaSVGGate.maxTextCharacters || weight > RemediaSVGGate.maxExpandedElements { stop(parser) }
    }

    var isBounded: Bool {
        // What the sheets hold, counted wider than either SwiftDraw reads them: a selector ends at
        // a "," or a "{", and a declaration has a ":" for 0.29.0, and for 0.30.0 ends at a ";" or
        // with its rule.
        var (commas, braces, inSheets) = (0, 0, 0)
        for sheet in sheets {
            var (colons, ends) = (0, 0)
            for byte in sheet.utf8 {
                switch byte {
                case 0x2C: commas += 1
                case 0x7B: (braces, ends) = (braces + 1, ends + 1)
                case 0x3A: colons += 1
                case 0x3B: ends += 1
                default: break
                }
            }
            inSheets += max(colons, ends)
        }
        let selectors = commas + braces
        guard selectors <= RemediaSVGGate.maxSelectors, declarations + inSheets <= RemediaSVGGate.maxDeclarations,
              (commas + 1) * inSheets <= RemediaSVGGate.maxSelectorDeclarations,
              selectors * inSheets <= RemediaSVGGate.maxSelectorCopies else { return false }
        var rules: [Rule] = []
        var plain: [Pick: Int] = [:]
        var others = 0
        for sheet in sheets {
            guard RemediaSVGGate.marksAreFew(sheet), RemediaSVGGate.readsAsBytes(sheet),
                  RemediaSVGGate.commentsScanQuickly(Array(sheet.utf8)) else { return false }
            // With the comments out, two runs of marks that stood either side of one are one run.
            let readings = RemediaSVGGate.readings(of: sheet)
            guard readings.allSatisfy(RemediaSVGGate.marksAreFew) else { return false }
            for text in Set(readings) {
                let bytes = Array(text.utf8)
                guard RemediaSVGGate.isPlainStyle(bytes, endsAtBrace: true),
                      let weight = Self.ruleWeight(of: bytes, into: &plain) else { return false }
                others += weight
                stops += bytes.count(where: RemediaSVGGate.isScannerStop)
                guard stops <= RemediaSVGGate.maxScannerStops, let found = self.rules(in: bytes) else { return false }
                rules += found
            }
        }
        guard apply(rules), link() else { return false }
        measured = Array(repeating: nil, count: scopes.count)
        guard let whole = size(ofScope: 0, at: 0) else { return false }
        guard whole.elements * sheets.count <= RemediaSVGGate.maxSheetLookups else { return false }
        // The matcher's work (`maxRuleTests`), in halves.
        var tests = whole.elements * others
        guard !plain.isEmpty else { return tests <= 2 * RemediaSVGGate.maxRuleTests }
        for element in elements {
            var weight = plain[.tag(element.tag)] ?? 0
            for id in Set(element.ids.map { RemediaSVGGate.bare($0).lowercased() }) {
                weight += plain[.id(id)] ?? 0
            }
            for name in Set(element.classes.split(whereSeparator: { !RemediaSVGGate.isNameByte($0) })) {
                weight += plain[.cls(String(decoding: name, as: UTF8.self))] ?? 0
            }
            tests += element.times * weight
            guard tests <= 2 * RemediaSVGGate.maxRuleTests else { return false }
        }
        return true
    }

    /// The ids a stretch names that an element of the file has.
    private func ids(named piece: ArraySlice<UInt8>) -> [String] {
        let key = Array(piece)
        if let known = resolved[key] { return known }
        let found = RemediaSVGGate.names(for: piece).filter { named[$0] != nil }.sorted()
        resolved[key] = found
        return found
    }

    /// The ids a piece of a stylesheet names with `url(...)`. Nil as `urlPieces` is.
    private func ids(namedIn bytes: ArraySlice<UInt8>) -> [String]? {
        stretches(in: bytes)?.flatMap(ids(named:))
    }

    /// What the selectors of a stylesheet weigh for the matcher of SwiftDraw 0.30.0
    /// (`maxRuleTests`), in halves: two for each selector and one for each byte of it, eight for a
    /// "~" or a "+", since what it keeps for a step that looks among an element's siblings is four
    /// times what it keeps for another (1,000 selectors of six such steps over 300 shapes took
    /// 280 MB). A plain selector weighs under its name, any other under `others`. Nil when a
    /// quote holds a line end, and when a selector asks for a word or a part of an attribute
    /// or asks in any capitals (`asksForNoSearch`): SwiftDraw splits, searches or rewrites the
    /// whole attribute for each rule, and 100 rules over one attribute of 100 KB did not return.
    ///
    /// SwiftDraw reads the selectors of a rule from the end of the block before it to the next
    /// "{" outside a quote, and a block to the "}" that closes it, braces inside it counted and
    /// those in a quote not; a quote ends at the quote that began it or at any of Unicode's line
    /// ends. With no line end in a quote, a quote and so a block end for it where they end here
    /// (a backslash, which it reads on past, is let through only where it changes neither:
    /// `escapesOnlyLeadingDigits`). A "}" that closes nothing is part of the selectors that
    /// follow, and so is a rule that begins with "@", which it passes over: both are counted. It
    /// cuts the selectors at each "," outside a quote and a bracket: here they are cut at every
    /// one, and a piece that is no plain name is an other.
    private static func ruleWeight(of bytes: [UInt8], into plain: inout [Pick: Int]) -> Int? {
        var (others, depth, start) = (0, 0, 0)
        var quote: UInt8?
        for (index, byte) in bytes.enumerated() {
            if let open = quote {
                if byte == open {
                    quote = nil
                } else if (0x0A...0x0D).contains(byte)
                    || (byte == 0x85 && index > 0 && bytes[index - 1] == 0xC2)
                    || (byte | 1 == 0xA9 && index > 1 && bytes[index - 1] == 0x80 && bytes[index - 2] == 0xE2) {
                    return nil
                }
            } else if byte == 0x22 || byte == 0x27 {
                quote = byte
            } else if byte == 0x7B {
                if depth == 0 {
                    guard asksForNoSearch(bytes[start..<index]) else { return nil }
                    for selector in bytes[start..<index].split(separator: 0x2C, omittingEmptySubsequences: false) {
                        let written = selector.drop(while: RemediaSVGGate.isSpace)
                        let weight = 2 + written.count + 7 * written.count(where: { $0 == 0x7E || $0 == 0x2B })
                        if let pick = Pick(written) { plain[pick, default: 0] += weight } else { others += weight }
                    }
                }
                depth += 1
            } else if byte == 0x7D, depth > 0 {
                depth -= 1
                if depth == 0 { start = index + 1 }
            }
        }
        return others
    }

    /// Whether the selectors of a rule ask for no word or part of an attribute ("~=", "*=") and
    /// for no match in any capitals (an "i" before a "]"), judged byte by byte with no regard to
    /// quotes: SwiftDraw 0.30.0 passes over a pseudo-class's round brackets to the ")" whatever
    /// quotes stand between, so what a quote seems to hold here can be a selector to it (ten
    /// rules written so, over one attribute of 100 KB, did not return). It takes any of
    /// Unicode's white space round the "i".
    // ponytail: an "i" counts unless a name byte or the "=" stands right before it, and so does
    // any byte that is not ASCII before the "]": `[a= i]` and `[a=é]` are refused, which no
    // drawing tool writes. Read the selector as SwiftDraw's scanner does to let them through.
    private static func asksForNoSearch(_ selectors: ArraySlice<UInt8>) -> Bool {
        for (index, byte) in zip(selectors.indices, selectors) where index > selectors.startIndex {
            let before = selectors[index - 1]
            if byte == 0x3D, before == 0x7E || before == 0x2A { return false }
            guard byte == 0x5D, let last = selectors[..<index].lastIndex(where: { !RemediaSVGGate.isSpace($0) }) else { continue }
            if selectors[last] >= 0x80 { return false }
            guard RemediaSVGGate.lowered(selectors[last]) == 0x69, last > selectors.startIndex else { continue }
            let lead = RemediaSVGGate.lowered(selectors[last - 1])
            let isName = (0x61...0x7A).contains(lead) || (0x30...0x39).contains(lead) || lead == 0x2D || lead == 0x5F
            if !isName, lead != 0x3D { return false }
        }
        return true
    }

    /// The rules of a stylesheet that apply a reference, each under the selectors it is written
    /// for. Nil when the sheet is not so plain that both SwiftDraws must read such a rule as it is
    /// read here: no "@" rule, nothing odd in a quote or a bracket, braces in pairs, declarations
    /// 0.29.0 stays inside, and a plain selector over every rule that makes a reference, whether
    /// or not an element has the id: SwiftDraw looks for it all the same.
    private func rules(in sheet: [UInt8]) -> [Rule]? {
        guard let all = RemediaSVGGate.urlPieces(in: sheet[...]) else { return nil }
        // `SVGSafetyCheck` finds each of them again, under whatever selector, and keeps 460 bytes
        // for it: 500,000 in five sheets took 229 MB.
        references += all.count
        guard references <= RemediaSVGGate.maxReferences else { return nil }
        guard !all.isEmpty else { return [] }
        guard !sheet.contains(0x40), RemediaSVGGate.isInert(sheet) else { return nil }
        var found: [Rule] = []
        var rest = sheet[...]
        while let start = rest.firstIndex(of: 0x7B) {
            let prelude = rest[..<start]
            guard !prelude.contains(0x7D), let end = rest[start...].firstIndex(of: 0x7D) else { return nil }
            let body = rest[(start + 1)..<end]
            guard !body.contains(0x7B), RemediaSVGGate.keysStayInside(body),
                  ids(namedIn: prelude)?.isEmpty == true, let pieces = stretches(in: body) else { return nil }
            if !pieces.isEmpty {
                let targets = pieces.flatMap(ids(named:))
                let onlyClips = RemediaSVGGate.namesOnlyClips(body)
                for selector in prelude.split(separator: 0x2C, omittingEmptySubsequences: false) {
                    guard let pick = Pick(selector) else { return nil }
                    found.append(Rule(pick: pick, targets: targets, lookups: pieces.count, onlyClips: onlyClips))
                }
            }
            rest = rest[(end + 1)...]
        }
        return rest.allSatisfy(RemediaSVGGate.isSpace) ? found : nil
    }

    /// Hands each rule's references to the elements it picks: by name, class or id in any
    /// capitals, which is wider than either SwiftDraw matches. False when there are too many.
    private func apply(_ rules: [Rule]) -> Bool {
        guard !rules.isEmpty else { return true }
        var byTag: [String: [Int]] = [:]
        var byClass: [String: [Int]] = [:]
        var byID: [String: [Int]] = [:]
        for (index, element) in elements.enumerated() {
            byTag[element.tag, default: []].append(index)
            for name in Set(element.classes.split(whereSeparator: { !RemediaSVGGate.isNameByte($0) })) {
                byClass[String(decoding: name, as: UTF8.self), default: []].append(index)
            }
            for id in Set(element.ids.map { RemediaSVGGate.bare($0).lowercased() }) {
                byID[id, default: []].append(index)
            }
        }
        var handed = 0
        for rule in rules {
            let picked: [Int]
            switch rule.pick {
            case .tag(let name): picked = byTag[name] ?? []
            case .cls(let name): picked = byClass[name] ?? []
            case .id(let name): picked = byID[name] ?? []
            }
            handed += picked.count * (rule.targets.count + rule.lookups)
            guard handed <= RemediaSVGGate.maxReferences else { return false }
            for index in picked {
                elements[index].ruledLookups += rule.lookups
                if rule.onlyClips { elements[index].ruledOthers += rule.targets } else { elements[index].ruledPaints += rule.targets }
            }
        }
        return true
    }

    /// Turns what each element names into edges of its scope. An element's paint is drawn again
    /// by everything under it, and by whatever a link under it brings in: a pattern of 3,000
    /// shapes on a `use` of 3,000 is nine million.
    private func link() -> Bool {
        var inherited: [[String]] = []
        inherited.reserveCapacity(elements.count)
        // The paints an element has or takes from above, as written: one that names nothing is
        // looked for all the same.
        var written: [Int] = []
        written.reserveCapacity(elements.count)
        var count = 0
        for element in elements {
            let above = element.fresh || element.parent < 0 ? [] : inherited[element.parent]
            let own = element.paints.flatMap(ids(named:)) + element.ruledPaints
            let paints = own.isEmpty ? above : above + own
            inherited.append(paints)
            let lookups = (element.fresh || element.parent < 0 ? 0 : written[element.parent]) + element.paints.count + element.ruledLookups
            written.append(lookups)
            // A gradient or a pattern that takes after another is found in the lists. Anything
            // else a link names is found by going through the drawing: all of it is counted, since
            // an id that an element has is no id SwiftDraw must find.
            let inLists = Self.listed.contains(element.tag)
            let steps = (lookups + element.others.count + (inLists ? element.links.count : 0)) * listedCount
                + (inLists ? 0 : element.links.count * elements.count)
            scopes[element.scope].elements += element.times * (steps / RemediaSVGGate.stepsAUnit)
            let links = element.links.flatMap(ids(named:))
            let others = element.others.flatMap(ids(named:)) + element.ruledOthers
            count += links.count + others.count + paints.count + links.count * paints.count
            guard count <= RemediaSVGGate.maxReferences else { return false }
            for id in links + others + paints {
                scopes[element.scope].edges.append((id, element.depth))
            }
            for link in links {
                for paint in paints {
                    scopes[element.scope].products.append((link, paint, element.depth))
                }
            }
        }
        return true
    }

    private func size(ofScope index: Int, at depth: Int) -> Size? {
        if let known = measured[index] { return depth + known.height <= RemediaSVGGate.maxDepth ? known : nil }
        guard depth <= RemediaSVGGate.maxDepth, visiting.insert(index).inserted else { return nil }
        defer { visiting.remove(index) }
        let scope = scopes[index]
        var total: Size = (scope.elements, scope.height)
        for child in scope.children {
            guard let size = size(ofScope: child.scope, at: depth + child.depth) else { return nil }
            total = (total.elements + size.elements, max(total.height, child.depth + size.height))
        }
        for edge in scope.edges {
            guard let size = size(ofID: edge.id, at: depth + edge.depth) else { return nil }
            total = (total.elements + size.elements, max(total.height, edge.depth + size.height))
        }
        for product in scope.products {
            guard let link = size(ofID: product.link, at: depth + product.depth),
                  let paint = size(ofID: product.paint, at: depth + product.depth + link.height) else { return nil }
            total = (total.elements + link.elements * paint.elements, max(total.height, product.depth + link.height + paint.height))
        }
        guard total.elements <= RemediaSVGGate.maxExpandedElements, depth + total.height <= RemediaSVGGate.maxDepth else { return nil }
        measured[index] = total
        return total
    }

    /// The largest of the elements an id names: SwiftDraw draws one of them.
    private func size(ofID id: String, at depth: Int) -> Size? {
        if let known = sizes[id] { return depth + known.height <= RemediaSVGGate.maxDepth ? known : nil }
        var most: Size = (0, 0)
        for index in named[id] ?? [] {
            guard let size = size(ofScope: index, at: depth) else { return nil }
            most = (max(most.elements, size.elements), max(most.height, size.height))
        }
        sizes[id] = most
        return most
    }
}
