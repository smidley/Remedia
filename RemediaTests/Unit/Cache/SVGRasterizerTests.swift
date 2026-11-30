// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright (C) 2025-2026 Bain Gurley

import ImageIO
import XCTest
@testable import Remedia

/// Every hostile file here crashed or hung SwiftDraw before `SVGSafetyCheck` caught it.
@MainActor
final class SVGRasterizerTests: XCTestCase {

    private func svg(_ body: String, root: String = ##"viewBox="0 0 10 10""##) -> Data {
        Data(##"<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" \##(root)>\##(body)</svg>"##.utf8)
    }

    private func image(_ data: Data, maxPixelSize: CGFloat = 256) -> CGImage? {
        SVGRasterizer.cgImage(from: data, maxPixelSize: maxPixelSize)
    }

    private func rgb(of image: CGImage, x: Int, y: Int) -> [UInt8] {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return Array(pixel.prefix(3))
    }

    func test_decode_rendersOffThePool() async {
        let data = svg(##"<rect width="10" height="10" fill="#fff"/>"##)
        let decoded = await SVGRasterizer.decode(data, maxPixelSize: 64)
        XCTAssertEqual(decoded?.width, 64)
        let rejected = await SVGRasterizer.decode(Data("not svg".utf8), maxPixelSize: 64)
        XCTAssertNil(rejected)
    }

    // MARK: - Detection

    func test_isSVG_acceptsCommonOpenings() {
        XCTAssertTrue(SVGRasterizer.isSVG(svg("")))
        XCTAssertTrue(SVGRasterizer.isSVG(Data(##"<?xml version="1.0"?><!-- Inkscape --><svg/>"##.utf8)))
        XCTAssertTrue(SVGRasterizer.isSVG(Data("\u{FEFF}\n  <SVG/>".utf8)))
    }

    func test_isSVG_rejectsOtherBytes() {
        XCTAssertFalse(SVGRasterizer.isSVG(Data("<!doctype html><html><svg/></html>".utf8)))
        XCTAssertFalse(SVGRasterizer.isSVG(Data("not an image <svg".utf8)))
        XCTAssertFalse(SVGRasterizer.isSVG(Data([0x89, 0x50, 0x4E, 0x47])))
    }

    // MARK: - Rendering

    func test_scalesLongestEdgeToMaxPixelSize_upAndDown() throws {
        let wide = svg("", root: ##"width="20" height="10""##)
        var rendered = try XCTUnwrap(image(wide))
        XCTAssertEqual([rendered.width, rendered.height], [256, 128])
        rendered = try XCTUnwrap(image(svg("", root: ##"viewBox="0 0 1000 2000""##), maxPixelSize: 100))
        XCTAssertEqual([rendered.width, rendered.height], [50, 100])
    }

    func test_drawsUprightWithColor() throws {
        let rendered = try XCTUnwrap(image(svg(##"<rect width="10" height="5" fill="#ff0000"/><rect y="5" width="10" height="5" fill="#0000ff"/>"##)))
        XCTAssertEqual(rgb(of: rendered, x: 128, y: 40), [255, 0, 0])
        XCTAssertEqual(rgb(of: rendered, x: 128, y: 216), [0, 0, 255])
    }

    func test_repeatedIdsAndGradientsFromCSSStillRender() {
        XCTAssertNotNil(image(svg(##"<g id="Group"><g id="Group"><rect id="Group" width="1" height="1"/></g></g>"##)))
        XCTAssertNotNil(image(svg(##"<style>.a{fill:url(#g)}</style><linearGradient id="g"/><rect class="a" width="1" height="1"/>"##)))
    }

    /// The real path runs on a concurrency worker's small stack, in a Debug build's large frames here.
    func test_deepestAllowedFiles_fitAWorkerStack() async {
        let nested = String(repeating: "<g>", count: 60) + String(repeating: "</g>", count: 60)
        var chain = ##"<defs><rect id="u0" width="1" height="1"/>"##
        for level in 1...20 { chain += ##"<g id="u\##(level)"><use xlink:href="#u\##(level - 1)"/></g>"## }
        chain += ##"</defs><use xlink:href="#u20"/>"##
        let files = [svg(nested), svg(chain)]

        let rendered = await Task.detached { files.map { SVGRasterizer.cgImage(from: $0, maxPixelSize: 64) != nil } }.value
        XCTAssertEqual(rendered, [true, true])
    }

    // MARK: - Hostile files

    func test_rejectsReferenceCycles() {
        XCTAssertNil(image(svg(##"<g id="a"><use xlink:href="#a"/></g>"##)))
        XCTAssertNil(image(svg(##"<g id="a"><use href="#b"/></g><g id="b"><use href="#a"/></g><use href="#a"/>"##)))
        XCTAssertNil(image(svg(##"<mask id="m"><rect width="1" height="1" mask="url(#m)"/></mask><rect width="1" height="1" mask="url(#m)"/>"##)))
        XCTAssertNil(image(svg(##"<pattern id="p" width="1" height="1"><rect width="1" height="1" style="fill:url('#p')"/></pattern><rect width="1" height="1" fill="url(#p)"/>"##)))
    }

    func test_rejectsPatternFilledFromStylesheet() {
        XCTAssertNil(image(svg(##"<style>.a{fill:url(#p)}</style><pattern id="p" width="1" height="1"><rect class="a" width="1" height="1"/></pattern><rect class="a" width="1" height="1"/>"##)))
    }

    func test_rejectsDeepNestingAndLongChains() {
        XCTAssertNil(image(svg(String(repeating: "<g>", count: 5000) + String(repeating: "</g>", count: 5000))))
        var chain = ##"<rect id="u0" width="1" height="1"/>"##
        for level in 1...2000 { chain += ##"<g id="u\##(level)"><use href="#u\##(level - 1)"/></g>"## }
        XCTAssertNil(image(svg(chain + ##"<use href="#u2000"/>"##)))
    }

    func test_rejectsExponentialExpansionAndHugeFlatFiles() {
        var bomb = ##"<rect id="l0" width="1" height="1"/>"##
        for level in 1...10 {
            bomb += ##"<g id="l\##(level)">"## + String(repeating: ##"<use href="#l\##(level - 1)"/>"##, count: 10) + "</g>"
        }
        XCTAssertNil(image(svg(bomb)))
        XCTAssertNil(image(svg(String(repeating: ##"<rect width="1" height="1"/>"##, count: 20_001))))
    }

    func test_rejectsRootSizesThatTrapConvertingToInt() {
        for root in [##"width="1e300" height="1""##, ##"width="NaN" height="1""##, ##"viewBox="0 0 inf inf""##, ##"viewBox="0 0 1e30 1""##] {
            XCTAssertNil(image(svg("", root: root)), root)
        }
    }

    func test_rejectsPathDataAfterClosepath() {
        for path in ["M0 0Z1", "M0 0 Z x", "M0 0z,"] {
            XCTAssertNil(image(svg(##"<path d="\##(path)"/>"##)), path)
        }
        XCTAssertNotNil(image(svg(##"<path d="M0 0L1 1Z M2 2L3 3z"/>"##)))
    }

    func test_rejectsEmbeddedFontsAndMalformedXML() {
        XCTAssertNil(image(svg(##"<style>@font-face{font-family:x;src:url(data:font/woff;base64,AAAA)}</style>"##)))
        XCTAssertNil(image(Data("<svg><g></svg>".utf8)))
    }

    // MARK: - What SVGSafetyCheck lets through (Remedia)

    // Each file refused through `image` below is small: SwiftDraw draws it, 22,500 shapes or half a
    // second of work, when `RemediaSVGGate` is not asked. Made larger the same way, each took a
    // gigabyte, or did not return, in SwiftDraw 0.29.0 behind `SVGSafetyCheck` (fuzzed 2026-11-18).
    // A file that crashes SwiftDraw at any size is put to the gate alone, and never drawn.

    private func rects(_ count: Int) -> String {
        String(repeating: ##"<rect width="1" height="1"/>"##, count: count)
    }

    private var pattern: String {
        ##"<pattern id="p" width="1" height="1">\##(rects(150))</pattern>"##
    }

    private func gatePasses(_ body: String, root: String = ##"viewBox="0 0 10 10""##) -> Bool {
        RemediaSVGGate.passes(svg(body, root: root))
    }

    func test_rejectsExpansionThroughAReferenceWrittenAnotherWay() {
        for form in ["URL(#m)", "url (#m)", "url(x#m)", "url(#%6d)"] {
            let masked = String(repeating: ##"<rect width="1" height="1" mask="\##(form)"/>"##, count: 150)
            XCTAssertNil(image(svg(##"<mask id="m">\##(rects(150))</mask>"## + masked)), form)
        }
        for form in ["x#a", "#%61", " #a"] {
            let uses = String(repeating: ##"<use xlink:href="\##(form)"/>"##, count: 150)
            XCTAssertNil(image(svg(##"<g id="a">\##(rects(150))</g>"## + uses)), form)
        }
    }

    func test_rejectsExpansionThroughAnIdOnAnotherKindOfElement() {
        let masked = String(repeating: ##"<rect width="1" height="1" mask="url(#m)"/>"##, count: 150)
        XCTAssertNil(image(svg(##"<g id="m"/><mask id="m">\##(rects(150))</mask>"## + masked)))
    }

    func test_rejectsExpansionThroughAPaintThatIsInherited() {
        XCTAssertNil(image(svg(pattern + ##"<g fill="url(#p)">\##(rects(150))</g>"##)), "by what is under the element")
        XCTAssertNil(image(svg(pattern + ##"<g id="a">\##(rects(150))</g><use xlink:href="#a" fill="url(#p)"/>"##)), "by what a use brings in")
        let ruled = String(repeating: ##"<rect class="a" width="1" height="1"/>"##, count: 150)
        XCTAssertNil(image(svg("<style>.a{fill:URL(#p)}</style>" + pattern + ruled)), "from a stylesheet")
        // SwiftDraw 0.29.0 passes over an element of another namespace and draws what is in it.
        XCTAssertNil(image(svg(pattern + ##"<g fill="url(#p)"><x:pattern xmlns:x="urn:x">\##(rects(150))</x:pattern></g>"##)), "under a pattern that is none")
    }

    /// The Greek question mark is a ";" to SwiftDraw: the style is a mask and a fill, which is inherited.
    func test_rejectsAStyleThatReadsOtherwiseACharacterAtATime() {
        let mask = ##"<mask id="m"><rect width="1" height="1"/></mask>"##
        XCTAssertNil(image(svg(pattern + mask + ##"<g style="mask:url(#m)\##u{37E}fill:url(#p)">\##(rects(150))</g>"##)))
        // An accent on the bracket: SwiftDraw reads on to the next one.
        let masked = String(repeating: ##"<rect width="1" height="1" mask="url(#x)\##u{301}m)"/>"##, count: 150)
        XCTAssertFalse(gatePasses(##"<mask id="x)\##u{301}m">\##(rects(150))</mask>"## + masked))
    }

    func test_rejectsNestedDrawingsThatDoubleTheWork() {
        let nest = ##"<svg width="10" height="10" viewBox="0 0 10 10">"##
        XCTAssertNil(image(svg(String(repeating: nest, count: 7) + rects(200) + String(repeating: "</svg>", count: 7))))
    }

    func test_rejectsAUseThatDrawsALongPathOrATextManyTimes() {
        let path = ##"<path id="a" d="M0 0\##(String(repeating: " l1 1 l-1 0", count: 940))"/>"##
        XCTAssertNil(image(svg(path + String(repeating: ##"<use xlink:href="#a"/>"##, count: 2000))))
        let text = ##"<text id="a" font-size="1" y="5">\##(String(repeating: "W", count: 100))</text>"##
        XCTAssertNil(image(svg(text + String(repeating: ##"<use xlink:href="#a"/>"##, count: 250))))
    }

    func test_rejectsLongTextLongFontListsAndLongPointLists() {
        XCTAssertNil(image(svg(##"<text font-size="1" y="5">\##(String(repeating: "W", count: 1500))</text>"##)))
        let fonts = (0..<20).map { "f\($0)" }.joined(separator: ",")
        let texts = String(repeating: ##"<text font-size="1" y="5">a</text>"##, count: 3)
        XCTAssertNil(image(svg(##"<g font-family="\##(fonts)">\##(texts)</g>"##)))
        XCTAssertNil(image(svg(##"<g style="font-family:\##(fonts)">\##(texts)</g>"##)))
        XCTAssertNil(image(svg(##"<polygon points="\##(String(repeating: "1,1 2,0 ", count: 33_000))"/>"##)))
    }

    func test_rejectsClosepathsThatSendSwiftDrawBackOverThePath() {
        XCTAssertNil(image(svg(##"<path d="M0 0 l1 1\##(String(repeating: "z", count: 3000))"/>"##)), "in a row")
        XCTAssertNil(image(svg(##"<path d="M0 0\##(String(repeating: " l1 1z", count: 20_000))"/>"##)), "one after each segment")
    }

    /// SwiftDraw looks an attribute up in the `style` first, where `SVGSafetyCheck` does not read one.
    func test_rejectsWhatAStyleAttributeHides() {
        let masked = String(repeating: ##"<rect width="1" height="1" mask="url(#m)"/>"##, count: 150)
        XCTAssertNil(image(svg(##"<mask style="id:m">\##(rects(150))</mask>"## + masked)), "an id")
        XCTAssertNil(image(svg(##"<path style="d:M0 0 l1 1\##(String(repeating: "z", count: 3000))"/>"##)), "path data")
        // Each of these three crashes SwiftDraw 0.29.0, or it does not return.
        XCTAssertFalse(gatePasses(##"<g style="id:a"><use xlink:href="#a"/></g>"##), "a cycle")
        XCTAssertFalse(gatePasses(##"<path style="d:M0 0 L5 5 z 1 1"/>"##), "data after a closepath")
        XCTAssertFalse(gatePasses("", root: ##"style="width:1e30;height:1e30""##), "a root size")
        XCTAssertFalse(gatePasses(##"<svg style="viewBox:0 0 1e30 1e30"><rect width="1" height="1"/></svg>"##), "a size inside")
    }

    func test_rejectsAStylesheetOfCommentsLeftOpen() {
        XCTAssertNil(image(svg("<style>" + String(repeating: "/* ", count: 3000) + "</style>" + rects(1))))
    }

    func test_rejectsAnEmbeddedFontInAnyCapitals() {
        XCTAssertFalse(gatePasses("<style>@FONT-FACE{font-family:x;src:url(data:font/woff;base64,AAAA)}</style>"))
    }

    /// What design tools write goes on drawing: the second gate counts wider, and must not refuse these.
    func test_drawsWhatDesignToolsWrite() {
        let stops = ##"<stop offset="0" stop-color="#f00"/><stop offset="1" stop-color="#00f"/>"##
        let files: [String: Data] = [
            "a stylesheet's clip path, gradient and quoted font": svg(
                "<style type=\"text/css\">\n\t.st0{clip-path:url(#SVGID_2_);}\n\t.st1{fill:url(#SVGID_3_);}\n\t.st2{font-family:'MyriadPro-Regular';}\n\t.st3{font-size:2px;}\n</style>"
                    + ##"<defs><rect id="SVGID_1_" width="10" height="10"/></defs>"##
                    + ##"<clipPath id="SVGID_2_"><use xlink:href="#SVGID_1_" style="overflow:visible;"/></clipPath>"##
                    + ##"<linearGradient id="SVGID_3_" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="10" y2="0">"##
                    + ##"<stop offset="0" style="stop-color:#FF0000"/><stop offset="1" style="stop-color:#0000FF"/></linearGradient>"##
                    + ##"<g class="st0"><rect class="st1" width="10" height="10"/></g>"##
                    + ##"<text transform="matrix(1 0 0 1 1 5)" class="st2 st3">Channel</text>"##
            ),
            "a use with a paint": svg(
                ##"<defs><path id="path-1" d="M0 0h10v10H0z"/><linearGradient id="g" x1="0" y1="0" x2="1" y2="1">\##(stops)</linearGradient></defs>"##
                    + ##"<g id="Page-1" fill="none"><use id="Mask" fill="url(#g)" xlink:href="#path-1"/></g>"##
            ),
            "a paint on the root, defined inside it": svg(
                ##"<linearGradient id="g">\##(stops)</linearGradient><rect width="5" height="5"/><circle cx="7" cy="7" r="2"/>"##,
                root: ##"viewBox="0 0 10 10" fill="url(#g)""##
            ),
            "an id with a bracket in it": svg(
                ##"<g clip-path="url(#clip0_1_2)"><g id="Vector (Stroke)"><path fill-rule="evenodd" clip-rule="evenodd" d="M1 1H9V9H1V1Z" fill="#FF0000"/></g></g>"##
                    + ##"<defs><clipPath id="clip0_1_2"><rect width="10" height="10" fill="white"/></clipPath></defs>"##
            ),
            "a drawing inside the drawing": svg(##"<svg x="1" y="1" width="8" height="8" viewBox="0 0 10 10"><rect width="10" height="10" fill="#0f0"/></svg>"##),
            "labels, one in another script": svg(
                ##"<text x="1" y="3" font-family="Helvetica Neue, Arial, sans-serif" font-size="2">Sports</text>"##
                    + ##"<text x="1" y="6" font-size="2" font-family="ヒラギノ角ゴ ProN">ニュース 24</text>"##
                    + ##"<text x="1" y="9" font-size="1" style="fill:#f00;font-weight:bold">Télé Québec</text>"##
            ),
            "a stylesheet with a comment": svg(
                "<style>/* Generator: a design tool */\n.a{fill:url(#g)}\n.b{stroke:#000;fill:none}</style>"
                    + ##"<linearGradient id="g">\##(stops)</linearGradient><rect class="a" width="5" height="5"/><rect class="b" x="5" width="5" height="5"/>"##
            ),
            "a quoted reference": svg(##"<linearGradient id="g">\##(stops)</linearGradient><rect width="10" height="10" fill="url('#g')"/>"##),
            "a gradient that takes its stops from another": svg(
                ##"<defs><linearGradient id="a">\##(stops)</linearGradient><linearGradient id="b" xlink:href="#a" x1="0" y1="0" x2="10" y2="10" gradientUnits="userSpaceOnUse"/></defs>"##
                    + ##"<rect width="10" height="10" style="fill:url(#b);stroke:#000000;stroke-width:0.5"/>"##
            ),
            "a shape with classes and a transform list, used fifty times": svg(
                ##"<style>.a{fill:#f00}.b{stroke:#000;fill:none}</style>"##
                    + ##"<defs><rect id="a" class="a b" transform="translate(1 1) rotate(5)" width="1" height="1"/></defs>"##
                    + String(repeating: ##"<use xlink:href="#a"/>"##, count: 50)
            ),
            "attribute selectors beside a font, as a formula's stylesheet has them": svg(
                ##"<style>[data-frame],[data-line]{stroke-width:1px;fill:none}g[data-mml-node="merror"]>rect[data-background]{fill:yellow}"##
                    + ##".framed{stroke:red}.dotted{stroke-linecap:round;stroke-dasharray:none}text[data-c]{font-family:serif}</style>"##
                    + ##"<rect class="framed" data-frame="true" width="5" height="5"/><text data-c="1" y="9" font-size="2">x</text>"##
            ),
        ]
        for (name, file) in files {
            XCTAssertNotNil(image(file), name)
        }
    }

    /// A design tool that names a class by a UUID writes a name that begins with a digit with the
    /// digit's CSS escape: "\34 " is a 4, and the rest of the name follows the space. SwiftDraw
    /// reads no such escape: to 0.29.0 the name has a space in it, which no shape's class has, and
    /// 0.30.0 reads ".34" and then a name. So the rule colours nothing, and the logo draws as it
    /// drew before the gate (three of 10,517 real channel logos, 2026-11-19).
    func test_drawsAClassNameThatBeginsWithADigit_writtenWithItsEscape() throws {
        let escaped = ##".\34 2a9d1c6-7e0b-4f3a-8c25-1b9e6d0f4a73{fill:#00ff00;}"##
        let plain = ".b7c1f0e2-5a3d-4c8e-9f21-0d6a4e8b3c57{fill:#ff0000;}"
        let shapes = ##"<rect class="b7c1f0e2-5a3d-4c8e-9f21-0d6a4e8b3c57" width="10" height="5"/>"##
            + ##"<rect class="42a9d1c6-7e0b-4f3a-8c25-1b9e6d0f4a73" y="5" width="10" height="5"/>"##
        let rendered = try XCTUnwrap(image(svg("<style>\(escaped)\(plain)</style>" + shapes)), "the sheet's first rule")
        XCTAssertEqual(rgb(of: rendered, x: 128, y: 40), [255, 0, 0], "the rule after it is still read")
        XCTAssertEqual(rgb(of: rendered, x: 128, y: 216), [0, 0, 0], "SwiftDraw reads the escape as it is written: if this is green, read the gate's rule again")
        XCTAssertNotNil(image(svg("<style>\(plain)\(escaped)</style>" + shapes)), "after a rule")
        XCTAssertNotNil(image(svg("<style>\n\t\(plain)\n\t\(escaped)\n</style>" + shapes)), "on a line of its own")
        XCTAssertNotNil(image(svg(##"<style>.a, .\35 b-c,.\36 d{fill:#00ff00}</style>"## + shapes)), "in a list of names")
        let gradient = ##"<linearGradient id="g"><stop offset="0" stop-color="#f00"/><stop offset="1" stop-color="#00f"/></linearGradient>"##
        let filled = ##"<rect class="a" width="5" height="5"/>"##
        XCTAssertNotNil(image(svg("<style>.a{fill:url(#g)}\(escaped)</style>" + gradient + filled + shapes)), "beside a rule that names a gradient")
    }

    /// Any other backslash in a stylesheet or a `style` is refused, and each of these for its
    /// backslash alone: SwiftDraw 0.30.0 takes the character after one for no mark, so a rule or a
    /// declaration would end elsewhere than where it is read to end here.
    func test_rejectsAnyOtherBackslashInAStyle() {
        let sheets: [String: String] = [
            "an escaped brace": ##".a\{b{fill:red}"##,
            "an escaped semicolon": ##".a{fill:red\;stroke:blue}"##,
            "an escaped quote": ##".a{font-family:"x\"y\"z"}"##,
            "an escape in a declaration": ##".a{fill:\23 f00}"##,
            "the digit's escape in a declaration": ##".a{font-family:x,.\38 b}"##,
            "the digit's escape in a rule inside a rule": ##"g{.a{fill:red}.\38 b{fill:red}}"##,
            "the escape of a brace": ##".\7b a{fill:red}"##,
            "the escape of a semicolon, which begins with a 3": ##".\3b a{fill:red}"##,
            "the escape of a quote": ##".\22 a{fill:red}"##,
            "no space after the digit": ##".\38a{fill:red}"##,
            "three digits": ##".\380 a{fill:red}"##,
            "a tab after the digit": ".\\38\ta{fill:red}",
            "a line end after the digit": ".\\38\na{fill:red}",
            "two spaces after the digit": ##".\38  a{fill:red}"##,
            "no name after the space": ##".\38 {fill:red}"##,
            "inside a name": ##".a\38 b{fill:red}"##,
            "in an id": ##"#\38 a{fill:red}"##,
            "in an element's name": ##"\38 a{fill:red}"##,
            "in an element's name, after a letter": ##"a\38 b{fill:red}"##,
            "in a name that follows another": ##".a .\38 b{fill:red}"##,
            "in a name under another": ##".a>.\38 b{fill:red}"##,
            "in a name with an attribute": ##".\38 b[a=c]{fill:red}"##,
            "in a name with a state": ##".\38 b:hover{fill:red}"##,
            "in an attribute's quote": ##"[a=",.\38 b"]{fill:red}"##,
            "in a bracket": ##":not(.a,.\38 b){fill:red}"##,
            "in a rule inside an @ rule": ##"@media screen{.\38 b{fill:red}}"##,
            "after a quote that holds a brace": ##".a{x:"}.\38 b{y:"}"##,
            "after a closing brace too many": ##".a{fill:red}}.\38 b{fill:blue}"##,
            "before a rule that is not closed": ##".\38 b{fill:red}.c{fill:blue"##,
            "two backslashes": ##".\\38 a{fill:red}"##,
            "cut off after the backslash": ".a{fill:red}.\\",
            "cut off after the digit": ".a{fill:red}.\\38",
            "cut off after the space": ".a{fill:red}.\\38 ",
        ]
        for (name, sheet) in sheets {
            XCTAssertFalse(gatePasses("<style>\(sheet)</style>" + rects(1)), name)
            let without = sheet.replacingOccurrences(of: "\\", with: "")
            XCTAssertTrue(gatePasses("<style>\(without)</style>" + rects(1)), "\(name): it is the backslash that is refused")
        }
        XCTAssertFalse(gatePasses(##"<rect style="fill:\23 f00" width="1" height="1"/>"##), "in a style attribute")
        XCTAssertFalse(gatePasses(##"<rect style=".\38 a{fill:red}" width="1" height="1"/>"##), "the digit's escape in a style attribute")
        XCTAssertTrue(gatePasses(##"<rect style=".38 a{fill:red}" width="1" height="1"/>"##), "it is the backslash that is refused")
        // A name with the escape is no plain name: a rule under one may not make a reference.
        let gradient = ##"<linearGradient id="g"><stop offset="0" stop-color="#f00"/></linearGradient>"##
        XCTAssertFalse(gatePasses(##"<style>.\38 a{fill:url(#g)}</style>"## + gradient + rects(1)), "a reference under such a name")
    }

    // MARK: - What XMLParser itself takes long over (Remedia)

    // `SVGSafetyCheck` and SwiftDraw each read the file with an XMLParser, and a parser has done its
    // work on a tag before anybody is told of the tag. A DOCTYPE's entities, default attributes and
    // enumerations make a small file a large one, and so do a tag of very many attributes and very
    // many prefixes in scope: made larger the same way, the files here took `SVGSafetyCheck` from a
    // second to a minute, or stopped the app, before SwiftDraw had read a byte (measured
    // 2026-11-18). As above, a file refused through `image` is small and is drawn within a second
    // when `RemediaSVGGate` is not asked, but for the two that are timed.

    private func doctyped(_ subset: String, _ body: String) -> Data {
        Data("<!DOCTYPE svg [\(subset)]>".utf8) + svg(body)
    }

    /// The processor time this thread has used: a busy Mac does not change it.
    private func threadSeconds() -> Double {
        Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1_000_000_000
    }

    func test_rejectsAnEntityThatHoldsAnElement_orNamesAnother() {
        XCTAssertNil(image(doctyped(##"<!ENTITY e "<rect width='1' height='1'/>">"##, "&e;")), "an element")
        let nested = ##"<!ENTITY a "xxxxxxxxxx"><!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;&a;&a;">"##
        XCTAssertNil(image(doctyped(nested, ##"<rect class="&b;" width="1" height="1"/>"##)), "another entity")
    }

    /// `SVGSafetyCheck` stops the app on this file. Inside an entity XMLParser goes on telling it of
    /// elements after it has refused one, and it takes off its list an element it never put there.
    func test_rejectsAnEntityOfPathsThatStopsTheCheck() {
        XCTAssertNil(image(doctyped(##"<!ENTITY e "<path d='z1'/><path d='z1'/><path d='z1'/>">"##, "&e;")))
    }

    func test_rejectsEntitiesThatGrowWhereTheyAreUsed() {
        let text = "<text>" + String(repeating: "&e;", count: 70_000) + "</text>" + rects(1)
        XCTAssertNil(image(doctyped(##"<!ENTITY e "x">"##, text)), "70,000 references in a text")
        let long = ##"<!ENTITY e "\##(String(repeating: "x", count: 1000))">"##
        let shape = ##"<rect class="\##(String(repeating: "&e;", count: 3000))" width="1" height="1"/>"##
        XCTAssertNil(image(doctyped(long, shape)), "a kilobyte, 3,000 times in an attribute")
    }

    func test_rejectsDefaultAttributesByTheirNumberAndTheirSize() {
        let many = (0..<33).map { ##"a\##($0) CDATA "1""## }.joined(separator: " ")
        XCTAssertNil(image(doctyped("<!ATTLIST rect \(many)>", rects(1))), "33 of them")
        func classed(_ bytes: Int) -> String {
            ##"<!ATTLIST rect class CDATA "\##(String(repeating: "z", count: bytes))">"##
        }
        XCTAssertNil(image(doctyped(classed(1100), rects(1))), "1,100 bytes")
        XCTAssertNil(image(doctyped(classed(600), rects(2000))), "600 bytes on each of 2,000 shapes")
    }

    func test_rejectsATagOfThousandsOfAttributes_andHundredsOfPrefixesInScope() {
        let attributes = (0..<2000).map { ##"a\##($0)="1""## }.joined(separator: " ")
        XCTAssertNil(image(svg(##"<rect width="1" height="1" \##(attributes)/>"##)), "2,000 attributes")
        let prefixes = (0..<300).map { ##"xmlns:n\##($0)="urn:n""## }.joined(separator: " ")
        XCTAssertNil(image(svg(rects(1), root: ##"viewBox="0 0 10 10" \##(prefixes)"##)), "300 prefixes")
    }

    /// XMLParser reads UTF-7, in which a `<` or an `&` is not that byte: what the gate counts in the
    /// file's bytes would not be what the parser reads.
    func test_rejectsAnEncodingThatHidesTheBytes() {
        XCTAssertNil(image(Data(##"<?xml version="1.0" encoding="UTF-7"?>"##.utf8) + svg(rects(1))))
    }

    /// The gate is asked before `SVGSafetyCheck`, which takes forty seconds over four megabytes of
    /// these, and six over this file.
    func test_rejectsThousandsOfDrawingsInTheDrawing_beforeTheCheckReadsThem() {
        let file = svg(String(repeating: "<svg/>", count: 100_000))
        let before = threadSeconds()
        XCTAssertNil(image(file))
        XCTAssertLessThan(threadSeconds() - before, 2, "seconds of this thread's processor time")
    }

    /// XMLParser stops the app on an enumeration of 20,000 names, in its own code and before a
    /// delegate hears of the DOCTYPE: the names are counted in the file's bytes, by their `|`.
    func test_rejectsAnEnumerationOfManyNamesInADoctype() {
        let names = (0..<70).map { "t\($0)" }.joined(separator: "|")
        XCTAssertNil(image(doctyped("<!ATTLIST rect a (\(names)) #IMPLIED>", rects(1))), "70 names")
    }

    /// After an error inside a DOCTYPE, XMLParser tells a delegate nothing more and reads the DOCTYPE
    /// to its end all the same: four seconds over these declarations, with no limit asked. So the
    /// gate counts attribute declarations in the file's bytes, before any parser: 32 of them. The
    /// comment is what takes a file whose `<svg` comes late past `isSVG`.
    func test_rejectsAnErrorInADoctype_withoutReadingTheRestOfIt() {
        let declarations = (0..<100_000).map { ##"<!ATTLIST rect a\##($0) CDATA "v">"## }.joined()
        let file = Data("<!--<svg--><!DOCTYPE svg [<!ATTLIST rect a>\(declarations)]>".utf8) + svg(rects(1))
        let before = threadSeconds()
        XCTAssertNil(image(file))
        XCTAssertLessThan(threadSeconds() - before, 1, "seconds of this thread's processor time")
    }

    /// The same, where the declarations are one tag of 200,000 attributes: twenty seconds, and no
    /// number of tags to count. So the bytes of attribute declarations are counted too, each tag to
    /// the next `<`, which ends it for the parser: 4,096 in a file.
    func test_rejectsAnErrorInADoctype_thenOneLongAttributeDeclaration_withoutReadingIt() {
        let attributes = (0..<200_000).map { ##"a\##($0) CDATA "v""## }.joined(separator: " ")
        let file = Data("<!--<svg--><!DOCTYPE svg [<!ENTITY e><!ATTLIST rect \(attributes)>]>".utf8) + svg(rects(1))
        let before = threadSeconds()
        XCTAssertNil(image(file))
        XCTAssertLessThan(threadSeconds() - before, 1, "seconds of this thread's processor time")
    }

    /// What counting them in the bytes costs: these two draw, and are refused. Thirty short
    /// declarations and three thousand bytes of one are inside the limits.
    func test_countsAttributeDeclarationsInTheFilesBytes_whateverTheyDeclare() {
        func padded(_ spaces: Int) -> String {
            "<!ATTLIST rect" + String(repeating: " ", count: spaces) + ##" a CDATA "v">"##
        }
        XCTAssertNil(image(Data("<!--<svg-->".utf8) + doctyped(padded(5000), rects(1))), "5,000 bytes of one declaration")
        let empty = (0..<40).map { "<!ATTLIST e\($0)>" }.joined()
        XCTAssertNil(image(doctyped(empty, rects(1))), "40 declarations of no attribute")
        XCTAssertNotNil(image(doctyped(padded(3000), rects(1))), "3,000 bytes of one declaration")
        let thirty = (0..<30).map { "<!ATTLIST e\($0) a CDATA #IMPLIED>" }.joined()
        XCTAssertNotNil(image(doctyped(thirty, rects(1))), "30 declarations")
    }

    /// A file that names an encoding its bytes are not in. XMLParser frees what it reads from when it
    /// is stopped, and where the error is the encoding it goes on to use that: this gate, when it
    /// stopped the parser as it was told of an error, stopped the app on these two files (found
    /// 2026-11-18, by the fuzz pass, before the gate was in a build). It never stops the parser there.
    func test_rejectsAnEncodingTheBytesAreNotIn_withoutStoppingTheApp() {
        let ascii = Data(##"<?xml version="1.0" encoding="ascii"?>"##.utf8)
        XCTAssertNotNil(image(ascii + svg(rects(1))), "ASCII that is ASCII draws")
        XCTAssertNil(image(ascii + Data([0xEF, 0xBB, 0xBF]) + svg(rects(1))), "a byte order mark after the declaration")
        XCTAssertNil(image(ascii + svg("<desc>caf\u{E9}</desc>" + rects(1))), "a letter ASCII has not")
        XCTAssertFalse(RemediaSVGGate.passes(ascii + svg("<desc>caf\u{E9}</desc>" + rects(1))), "which the gate refuses itself")
    }

    /// What older tools write goes on drawing: entities for namespaces and styles, the `xlink` prefix
    /// as a default attribute, the plain DOCTYPE, a byte order mark, a banner of `=` in a comment, an
    /// enumeration of a few names, and bars where there is no DOCTYPE.
    func test_drawsWhatOlderToolsWrite_withADoctype() {
        let illustrator = [
            ##"<?xml version="1.0" encoding="iso-8859-1"?>"##,
            "<!-- Generator: Adobe Illustrator 10, SVG Export Plug-In . SVG Version: 3.0.0 Build 77)  -->",
            ##"<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.0//EN" "http://www.w3.org/TR/2001/REC-SVG-20010904/DTD/svg10.dtd" ["##,
            ##"<!ENTITY ns_flows "http://ns.adobe.com/Flows/1.0/"><!ENTITY ns_svg "http://www.w3.org/2000/svg">"##,
            ##"<!ENTITY ns_xlink "http://www.w3.org/1999/xlink"><!ENTITY st0 "fill:#FF0000;stroke:none;">"##,
            ##"<!ENTITY st1 "fill-rule:nonzero;clip-rule:nonzero;stroke:#000000;stroke-miterlimit:4;">]>"##,
            ##"<svg xmlns="&ns_svg;" xmlns:xlink="&ns_xlink;" xmlns:a="http://ns.adobe.com/AdobeSVGViewerExtensions/3.0/""##,
            ##" width="10" height="10" viewBox="0 0 10 10" style="overflow:visible;enable-background:new 0 0 10 10" xml:space="preserve">"##,
            ##"<g id="Layer_1" style="&st1;"><path style="&st0;" d="M1,1h8v8H1V1z"/><rect x="2" y="2" style="&st0;" width="3" height="3"/></g></svg>"##,
        ].joined(separator: "\n")
        let defaulted = [
            ##"<?xml version="1.0" standalone="no"?>"##,
            ##"<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 20010904//EN" "http://www.w3.org/TR/2001/REC-SVG-20010904/DTD/svg10.dtd" ["##,
            ##"<!ATTLIST svg xmlns:xlink CDATA #FIXED "http://www.w3.org/1999/xlink" xmlns:a3 CDATA #IMPLIED a3:scriptImplementation CDATA #IMPLIED>]>"##,
            ##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><defs><rect id="a" width="5" height="5" fill="#00f"/></defs><use xlink:href="#a"/></svg>"##,
        ].joined(separator: "\n")
        let plain = [
            ##"<?xml version="1.0" encoding="UTF-8" standalone="no"?>"##,
            ##"<!DOCTYPE svg PUBLIC "-//W3C//DTD SVG 1.1//EN" "http://www.w3.org/Graphics/SVG/1.1/DTD/svg11.dtd">"##,
        ].joined(separator: "\n")
        let banner = "<!-- " + String(repeating: "=", count: 60) + " -->\n<!-- a = b, c == d -->"
        let files: [String: Data] = [
            "entities for namespaces and styles": Data(illustrator.utf8),
            "the xlink prefix as a default attribute": Data(defaulted.utf8),
            "the plain DOCTYPE": Data(plain.utf8) + svg(rects(1)),
            "a byte order mark and a declaration": Data("\u{FEFF}<?xml version='1.0' encoding='utf-8'?>\n".utf8) + svg(rects(1)),
            "a banner in a comment": svg(banner + rects(1)),
            "an enumeration of three names": doctyped(##"<!ATTLIST rect a (x|y|z) "x">"##, rects(1)),
            "bars in a description, with no DOCTYPE": svg("<desc>" + String(repeating: "a | ", count: 200) + "</desc>" + rects(1)),
        ]
        for (name, file) in files {
            XCTAssertNotNil(image(file), name)
        }
    }

    // MARK: - What SwiftDraw takes long over in a stylesheet and in a lookup by id (Remedia)

    // SwiftDraw 0.29.0 reads every stylesheet again for each element, copies a rule's declarations for
    // each of its selectors, and walks the drawing for each id it looks up. Made larger the same way,
    // the files here took it from four seconds to half a minute or hundreds of megabytes, and one
    // did not return. Each is drawn within a second when `RemediaSVGGate` is not asked.

    func test_rejectsStylesheetsByTheirNumberTheirRulesAndTheirDeclarations() {
        let sheets = String(repeating: "<g><style>.a{fill:red}</style></g>", count: 700)
        XCTAssertNil(image(svg(sheets + rects(1))), "700 sheets, each read for every element")
        let rules = (0..<5100).map { ".c\($0){fill:red}" }.joined()
        XCTAssertNil(image(svg("<style>\(rules)</style>" + rects(1))), "5,100 rules")
        let declarations = (0..<50_100).map { "k\($0):1;" }.joined()
        XCTAssertNil(image(svg("<style>.a{\(declarations)}</style>" + rects(1))), "50,100 declarations in a rule")
        XCTAssertNil(image(svg(##"<rect style="\##(declarations)" width="1" height="1"/>"##)), "and in a style attribute")
        let same = (0..<4500).map { ".a{k\($0):1;l\($0):1;m\($0):1}" }.joined()
        XCTAssertNil(image(svg("<style>\(same)</style>" + rects(1))), "4,500 rules for one class")
        let list = (0..<2100).map { ".c\($0)" }.joined(separator: ",")
        let shared = (0..<2000).map { "k\($0):1;" }.joined()
        XCTAssertNil(image(svg("<style>\(list){\(shared)}</style>" + rects(1))), "2,100 selectors that share 2,000 declarations")
    }

    func test_rejectsLookupsByIdThatWalkTheDrawingEachTime() {
        let uses = String(repeating: ##"<use xlink:href="#a"/>"##, count: 2300)
        XCTAssertNil(image(svg(rects(1) + uses)), "2,300 uses of an id nothing has")
        let shapes = (0..<2100).map { ##"<rect id="i\##($0)" width="1" height="1"/>"## }.joined()
        let late = String(repeating: ##"<use xlink:href="#i2099"/>"##, count: 2100)
        XCTAssertNil(image(svg(shapes + late)), "2,100 uses of the last of 2,100 ids")
        let stops = ##"<stop offset="0" stop-color="#f00"/><stop offset="1" stop-color="#00f"/>"##
        let gradients = (0..<2300).map { ##"<linearGradient id="g\##($0)">\##(stops)</linearGradient>"## }.joined()
        let painted = String(repeating: ##"<rect width="1" height="1" fill="url(#g2299)"/>"##, count: 2300)
        XCTAssertNil(image(svg(gradients + painted)), "2,300 shapes painted from the last of 2,300 gradients")
    }

    func test_rejectsManyClassesAndALongTransformOnAShapeDrawnManyTimes() {
        let classes = String(repeating: "a ", count: 500)
        let classed = ##"<style>.zz{fill:red}</style><defs><rect id="a" class="\##(classes)" width="1" height="1"/></defs>"##
        XCTAssertNil(image(svg(classed + String(repeating: ##"<use xlink:href="#a"/>"##, count: 700))), "500 classes, 700 times")
        let transforms = String(repeating: "rotate(1) ", count: 300)
        let turned = ##"<defs><rect id="a" transform="\##(transforms)" width="1" height="1"/></defs>"##
        XCTAssertNil(image(svg(turned + String(repeating: ##"<use xlink:href="#a"/>"##, count: 900))), "300 transforms, 900 times")
    }

    // MARK: - What got past the gate at its first review (Remedia)

    // Found on 2026-11-18, before the gate was in a build: five kinds of file that
    // both checks passed. Each was a count kept for one thing at a time in a file that can hold
    // thousands of that thing, or a cost that nothing multiplied. The worst took SwiftDraw 0.29.0 forty
    // seconds or 888 MB, and one kept the gate itself busy for eighteen seconds.

    /// The gate looks up each stretch a `url(` might name an id with, a byte at a time, and stretches
    /// that start one inside the other share their bytes.
    func test_rejectsStretchesAfterAHashThatAddUpOverTheWholeFile() {
        let stretch = String(repeating: "(#", count: 40) + String(repeating: "a", count: 1776)
        func shapes(_ count: Int, _ open: String) -> String {
            (0..<count).map { ##"<rect \##(open)\##(stretch)\##($0))"/>"## }.joined()
        }
        XCTAssertFalse(gatePasses(shapes(40, ##"fill=""##)), "2.9 MB of stretches in forty attributes")
        XCTAssertFalse(gatePasses(shapes(40, ##"style="fill:"##)), "and in forty style attributes")
        func sheets(_ count: Int) -> String {
            let name = String(repeating: "a", count: 1000)
            return (0..<count).map { sheet in
                "<style>" + (0..<40).map { ".c\(sheet)x\($0){fill:url(#\(name))}" }.joined() + "</style>"
            }.joined() + rects(1)
        }
        XCTAssertFalse(gatePasses(sheets(30)), "1.2 MB of them in the rules of thirty stylesheets")
        XCTAssertTrue(gatePasses(sheets(10)), "0.4 MB of them there is read")
        XCTAssertTrue(gatePasses(shapes(10, ##"fill=""##)), "0.7 MB of them is read")
    }

    /// SwiftDraw 0.29.0 does everything in a nested `<svg>` twice, in one inside that four times, and
    /// so on: what a shape's points, its path, its `style` and a stylesheet cost is multiplied as the
    /// shape itself is, and a drawing more than three deep is refused.
    func test_rejectsWhatANestedDrawingReadsTwiceOver() {
        func nested(_ levels: Int, _ body: String) -> String {
            String(repeating: ##"<svg width="10" height="10">"##, count: levels - 1) + body + String(repeating: "</svg>", count: levels - 1)
        }
        XCTAssertFalse(gatePasses(nested(4, rects(2))), "a drawing four deep")
        let points = String(repeating: "1 2 ", count: 25_000)
        XCTAssertFalse(gatePasses(nested(3, ##"<polygon points="\##(points)"/>"##)), "100 KB of points, read four times")
        let path = ##"<path d="M0 0\##(String(repeating: " L1 1", count: 199))"/>"##
        XCTAssertFalse(gatePasses(nested(3, String(repeating: path, count: 1200))), "1.2 MB of paths, read four times")
        let styled = ##"<rect width="1" height="1" style="\##(String(repeating: "a:b;", count: 250))"/>"##
        XCTAssertFalse(gatePasses(nested(3, String(repeating: styled, count: 60))), "15,000 declarations, read four times")
        let rules = (0..<1500).map { ".c\($0){fill:red}" }.joined()
        XCTAssertFalse(gatePasses(nested(3, "<style>\(rules)</style>" + rects(1))), "1,500 rules, read four times")
        let plain = rects(2) + ##"<polygon points="1 1 4 1 4 4"/><style>.a{fill:red}</style>"##
        XCTAssertNotNil(image(svg(nested(3, plain))), "a small drawing three deep draws")
    }

    /// SwiftDraw 0.29.0 copies an element's whole text each time the parser hands it more of it, and
    /// the parser hands over a run at each line end written as two bytes, at each entity and at each
    /// CDATA section: 1.4 million runs took it half a minute.
    func test_rejectsCharacterDataThatArrivesInVeryManyRuns() {
        XCTAssertFalse(gatePasses(String(repeating: "a\r\n", count: 400_000) + rects(1)), "400,000 lines in the drawing")
        XCTAssertFalse(gatePasses("<desc>\(String(repeating: "&lt;", count: 400_000))</desc>" + rects(1)), "400,000 entities in a description")
        XCTAssertFalse(gatePasses(##"<text y="5">a\##(String(repeating: "\t\r\n", count: 400_000))b</text>"##), "400,000 blank lines in a text")
        let lines = ["<g>"] + Array(repeating: ##"  <rect width="1" height="1"/>"##, count: 3000) + ["</g>"]
        XCTAssertNotNil(image(svg("\r\n" + lines.joined(separator: "\r\n") + "\r\n")), "3,000 shapes on a line each, with such line ends, draw")
    }

    /// A grey PNG of that many pixels a side.
    private func png(_ side: Int) throws -> Data {
        let context = try XCTUnwrap(CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        let made = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(made, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination), "the PNG was not written")
        return made as Data
    }

    /// That PNG in a `data:` address on an `<image>`.
    private func picture(_ side: Int, as kind: String = "image/png", onLines: Bool = false) throws -> String {
        let text = try png(side).base64EncodedString(options: onLines ? [.lineLength76Characters, .endLineWithLineFeed] : [])
        return ##"<image xlink:href="data:\##(kind);base64,\##(text)" width="10" height="10"/>"##
    }

    /// A picture in a `data:` address is a few bytes of file and as many pixels as its header says:
    /// 30,000 by 30,000, a megabyte of file, took SwiftDraw 888 MB.
    func test_rejectsEmbeddedPicturesOfMorePixelsThanALogoHas() throws {
        XCTAssertFalse(gatePasses(try picture(5000)), "25 million pixels")
        XCTAssertFalse(gatePasses(try picture(5000, as: "image/jpeg")), "under another kind's name")
        XCTAssertFalse(gatePasses(try picture(5000, onLines: true)), "with its bytes on lines of 76")
        XCTAssertFalse(gatePasses(String(repeating: try picture(2500), count: 3)), "three of six million each")
        XCTAssertFalse(gatePasses(try picture(5000).replacingOccurrences(of: "xlink:href", with: "href")), "in an href with no prefix")
        let styled = try picture(5000).replacingOccurrences(of: ##"xlink:href="data:image/png;"##, with: ##"style="href:"##)
        XCTAssertFalse(gatePasses(styled), "in a style, after the marker alone")
        // SwiftDraw goes by the first marker in small letters, and the gate by the first in any: a
        // small picture after the one and a large one after the other.
        var small = try png(2)
        small.append(Data(count: (3 - small.count % 3) % 3))
        let twice = "data:image/png;BASE64,\(small.base64EncodedString());base64,\(try png(5000).base64EncodedString())"
        XCTAssertFalse(gatePasses(##"<image xlink:href="\##(twice)" width="10" height="10"/>"##), "after the second of two markers")
        XCTAssertTrue(gatePasses(try picture(2500)), "one of six million is read")
        XCTAssertNotNil(image(svg(try picture(1000))), "a million pixels draw")
    }

    /// SwiftDraw finds a font for each different character of a text that ASCII has not: 19,000 of
    /// them took it four seconds. Such a character counts as eight.
    func test_rejectsTextOfThousandsOfCharactersThatASCIIHasNot() {
        func texts(_ count: Int) -> String {
            (0..<count).map { text in
                let letters = (0..<900).compactMap { Unicode.Scalar(0x4E00 + text * 900 + $0) }
                return ##"<text y="5">\##(String(String.UnicodeScalarView(letters)))</text>"##
            }.joined()
        }
        XCTAssertFalse(gatePasses(texts(3)), "2,700 different characters")
        XCTAssertTrue(gatePasses(texts(2)), "1,800 of them are read")
        XCTAssertNotNil(image(svg(##"<text y="5" font-size="2">Ελληνικά 中央电视台</text>"##)), "a name in Greek and in Chinese draws")
    }

    // Three more of the same kind, found on the way to those five by trying an attribute of each
    // sort at the size a file may be.

    /// A DOCTYPE's entities grow a file's attributes past the four megabytes a file may be: 3.7 MB
    /// of paths as written and 2.1 MB more from 524 references took SwiftDraw 3.5 seconds.
    func test_rejectsAttributesThatEntitiesGrowPastWhatAFileMayHold() {
        let step = " L1 1"
        let entity = ##"<!ENTITY p "\##(String(repeating: step, count: 400))">"##
        func drawing(written: Int, references: Int) -> Data {
            let path = ##"<path d="M0 0\##(String(repeating: step, count: 199))"/>"##
            return doctyped(entity, String(repeating: path, count: written) + String(repeating: ##"<path d="M0 0&p;"/>"##, count: references))
        }
        XCTAssertFalse(RemediaSVGGate.passes(drawing(written: 2300, references: 1048)), "2.3 MB of paths as written and 2.1 MB more from entities")
        XCTAssertNotNil(image(drawing(written: 10, references: 20)), "a path that an entity writes out draws")
    }

    /// `SVGSafetyCheck` reads the size of an `<svg>` with a pattern that keeps 400 bytes for each
    /// number it finds: a `viewBox` of two million numbers took 813 MB.
    func test_rejectsTheSizeOfADrawingWrittenAsVeryManyNumbers() {
        let numbers = String(repeating: "1 ", count: 200)
        func sized(_ size: String) -> Data {
            Data(##"<svg xmlns="http://www.w3.org/2000/svg" \##(size)>\##(rects(1))</svg>"##.utf8)
        }
        XCTAssertFalse(RemediaSVGGate.passes(sized(##"viewBox="0 0 10 10 \##(numbers)""##)), "a viewBox of 204 numbers")
        XCTAssertFalse(RemediaSVGGate.passes(sized(##"width="\##(numbers)" height="10""##)), "a width of 200")
        XCTAssertFalse(gatePasses(##"<svg height="\##(numbers)">\##(rects(1))</svg>"##), "the height of a drawing inside another")
        XCTAssertNotNil(image(sized(##"viewBox="0.000 0.000 1024.000 1024.000" width="1024.000px" height="1024.000px""##)), "a size written out in full draws")
    }

    /// SwiftDraw 0.30.0 keeps a list of dashes once more for each shape that takes it: 100 KB of
    /// dashes on a group of 1,000 shapes took 636 MB, and over 19,000 it ran out of memory. A long
    /// list is refused with every other (`test_rejectsEveryListOfDashes`).
    func test_rejectsAListOfDashesLongerThanAnyRealOne() {
        let dashes = String(repeating: "1 2 ", count: 100)
        XCTAssertFalse(gatePasses(##"<g stroke-dasharray="\##(dashes)">\##(rects(2))</g>"##), "400 bytes of dashes on a group")
        XCTAssertFalse(gatePasses(##"<rect width="1" height="1" style="stroke:red;stroke-dasharray:\##(dashes)"/>"##), "in a style")
        XCTAssertFalse(gatePasses("<style>rect{stroke-dasharray:\(dashes)}</style>" + rects(2)), "in a stylesheet")
        let between = String(repeating: "1 2/**/ ", count: 100)
        XCTAssertFalse(gatePasses("<style>rect{stroke-dasharray:1 2/*;*/ \(between)}</style>" + rects(2)), "with comments in it, one over a semicolon")
        // SwiftDraw 0.30.0 ends no value inside a bracket of either kind, so a ";" there is no end.
        XCTAssertFalse(gatePasses("<style>rect{stroke-dasharray:1 [;] \(dashes)}</style>" + rects(2)), "its end inside a square bracket")
        XCTAssertFalse(gatePasses("<style>rect{stroke-dasharray:1 (;) \(dashes)}</style>" + rects(2)), "its end inside a round one")
    }

    // Five more that got past those eight rules: an attribute
    // the gate read for something else, a picture that is none, and things that are small one at a
    // time and were not added up. The app as it shipped hung on the first.

    /// `SVGSafetyCheck` keeps what it counts under the id of the innermost element that has one, and
    /// looks that id up three times for each element under it and once for each reference there.
    /// An id of 200 KB over 19,000 shapes took it six seconds, and one of four megabytes that held
    /// 599,000 `url(#a)` more than two minutes. Swift hashes an id that ASCII does not hold through
    /// a normalizer, twenty to fifty times slower: 1,024 such bytes over 90,000 references took
    /// four seconds.
    func test_rejectsAnIdLongerThanAnyRealOne() {
        let long = String(repeating: "a", count: 2000)
        XCTAssertFalse(gatePasses(##"<g id="\##(long)">\##(rects(2))</g>"##), "an id of 2,000 bytes")
        XCTAssertFalse(gatePasses(##"<g style="id:\##(long)">\##(rects(2))</g>"##), "in a style")
        XCTAssertFalse(gatePasses(##"<g xml:id="\##(long)">\##(rects(2))</g>"##), "under a prefix")
        XCTAssertFalse(gatePasses(##"<g id="\##(String(repeating: "é", count: 100))">\##(rects(2))</g>"##), "200 bytes that ASCII does not hold")
        let name = String(repeating: "Layer_1_copy_", count: 15)
        XCTAssertNotNil(image(svg(##"<g id="\##(name)">\##(rects(2))</g><use xlink:href="#\##(name)"/>"##)), "a layer's name of 195 bytes draws")
        XCTAssertNotNil(image(svg(##"<g id="Прямоугольник со скруглёнными углами, копия 12">\##(rects(2))</g>"##)), "and so does one of 84 bytes in Russian")
    }

    /// `SVGSafetyCheck` looks for a `url(#...)` in every attribute, whatever its name, and keeps each
    /// one it finds: 599,000 of them in a path's data took it 280 MB. They are counted in the
    /// attributes that make no reference too.
    func test_rejectsReferencesByTheThousandInAnAttributeThatMakesNone() {
        let references = String(repeating: "url(#a)", count: 150_000)
        for name in ["d", "transform", "class", "font-family", "xlink:href"] {
            XCTAssertFalse(gatePasses(##"<g \##(name)="\##(references)">\##(rects(1))</g>"##), "150,000 references in a \(name)")
        }
        XCTAssertFalse(gatePasses(##"<path d="\##(String(repeating: "url(#a ", count: 150_000))"/>"##), "and each left open")
        let path = ##"<path d="\##(String(repeating: "url(#a)", count: 60_000))"/>"##
        XCTAssertFalse(gatePasses(path + path), "60,000 in each of two paths")
        XCTAssertTrue(gatePasses(path), "60,000 in one are read")
        let inside = ##"<image width="5" height="5" xlink:href="data:image/svg+xml;utf8,&lt;svg fill='url(#a)'/&gt;"/>"##
        XCTAssertTrue(gatePasses(inside + rects(1)), "a reference inside an address is counted and read")
    }

    /// SwiftDraw hands what an address holds to UIImage, and on a Mac to NSImage, which reads a
    /// drawing too: an SVG of 20,000 by 20,000 under a PNG's name, 369 bytes of file, took 1.1 GB
    /// there. ImageIO finds no picture in one, so its pixels cannot be counted: it is refused.
    func test_rejectsAnAddressThatHoldsNoPictureImageIOReads() {
        func address(_ text: String, as kind: String = "image/png") -> String {
            ##"<image xlink:href="data:\##(kind);base64,\##(Data(text.utf8).base64EncodedString())" width="10" height="10"/>"##
        }
        let drawing = ##"<svg xmlns="http://www.w3.org/2000/svg" width="20000" height="20000"><rect width="20000" height="20000"/></svg>"##
        XCTAssertFalse(gatePasses(address(drawing)), "an SVG under a PNG's name")
        XCTAssertFalse(gatePasses(address("\n" + drawing, as: "image/jpeg")), "under a JPEG's, after a line end")
        XCTAssertFalse(gatePasses(address("only some text, and no picture")), "text")
        XCTAssertTrue(gatePasses(##"<image xlink:href="data:image/png;base64," width="10" height="10"/>"## + rects(1)), "an address that holds nothing is read")
        XCTAssertTrue(gatePasses(##"<a xlink:href="https://example.org/a#b">\##(rects(1))</a>"##), "and so is a link that is no such address")
    }

    /// A GIF of that many frames of a pixel each, in a `data:` address on an `<image>`.
    private func animated(_ frames: Int) -> String {
        let header: [UInt8] = Array("GIF89a".utf8) + [1, 0, 1, 0, 0x80, 0, 0, 0, 0, 0, 0xFF, 0xFF, 0xFF]
        let frame: [UInt8] = [0x2C, 0, 0, 0, 0, 1, 0, 1, 0, 0, 0x02, 0x02, 0x44, 0x01, 0x00]
        let bytes = header + Array(repeating: frame, count: frames).flatMap { $0 } + [0x3B]
        return ##"<image xlink:href="data:image/gif;base64,\##(Data(bytes).base64EncodedString())" width="10" height="10"/>"##
    }

    /// The gate asks ImageIO about each picture and about each frame of it: 3,000 pictures of 64
    /// frames kept the gate itself busy for two seconds. A file's pictures may have 1,024 in all.
    func test_rejectsPicturesAndTheirFramesByTheThousand() throws {
        XCTAssertFalse(gatePasses(String(repeating: try picture(1), count: 1100)), "1,100 pictures of a pixel each")
        XCTAssertFalse(gatePasses(String(repeating: animated(64), count: 20)), "twenty pictures of 64 frames each")
        XCTAssertFalse(gatePasses(animated(65)), "one of 65 frames")
        XCTAssertTrue(gatePasses(String(repeating: animated(64), count: 10)), "ten of 64 frames are read")
        XCTAssertNotNil(image(svg(String(repeating: try picture(2), count: 20) + rects(1))), "twenty small pictures draw")
    }

    /// SwiftDraw 0.29.0 looks for the end of each round bracket and each quote of a stylesheet with
    /// a scanner of its own, at 2.9 µs a pair: 1.75 million pairs, three and a half megabytes of
    /// sheet, took it five seconds, and 500,000 `url(#a)` under a class nothing has, 2.6. It reads
    /// a list of fonts with the same scanner: 1.9 million pairs in a `font-family` took three.
    func test_rejectsQuotesAndBracketsByTheHundredThousandWhereSwiftDrawStopsAtEach() {
        func sheet(_ pair: String, _ count: Int) -> String {
            "<style>.x{fill:\(String(repeating: pair, count: count))}</style>"
        }
        XCTAssertFalse(gatePasses(sheet("()", 150_000) + rects(1)), "150,000 pairs of brackets")
        XCTAssertFalse(gatePasses(sheet("''", 80_000) + rects(1)), "80,000 pairs of quotes")
        XCTAssertFalse(gatePasses(String(repeating: sheet("url(#a)", 30_000), count: 5) + rects(1)), "150,000 references in five sheets")
        let quotes = String(repeating: "''", count: 80_000)
        XCTAssertFalse(gatePasses(##"<text font-family="\##(quotes)">a</text>"##), "80,000 pairs of quotes in a list of fonts")
        XCTAssertFalse(gatePasses(##"<text style="font-family:\##(quotes)">a</text>"##), "and in a style's")
        XCTAssertTrue(gatePasses(sheet("()", 20_000) + rects(1)), "20,000 pairs are read")
        XCTAssertNotNil(image(svg(##"<text y="5" font-size="2" font-family="'Helvetica Neue', Arial">a</text>"##)), "a list of two fonts draws")
    }

    // MARK: - What a namespace declaration hid, and what Swift takes long to compare (Remedia)

    /// A namespace declaration (`xmlns:p="..."`) is one more attribute to `SVGSafetyCheck`, whose
    /// parser is told nothing of namespaces, and it looks for references there as anywhere. The
    /// gate's parser hands the declarations over apart from the attributes, where nothing counted
    /// them: 595,000 references in one declaration, on an element whose id is 125 bytes of
    /// combining marks, took that check three seconds and 280 MB.
    func test_rejectsReferencesByTheThousandInANamespaceDeclaration() {
        let references = String(repeating: "url(#a)", count: 140)
        func declared(_ count: Int, as name: String = "xmlns:p", _ address: String? = nil) -> String {
            String(repeating: ##"<g \##(name)="\##(address ?? references)"/>"##, count: count)
        }
        XCTAssertFalse(gatePasses(declared(800) + rects(1)), "112,000 references in 800 declarations")
        XCTAssertFalse(gatePasses(declared(800, as: "xmlns") + rects(1)), "in 800 of a namespace with no prefix")
        let written = String(repeating: "&#117;rl(#a)", count: 80)
        XCTAssertFalse(gatePasses(declared(1300, written) + rects(1)), "104,000, each written with a character reference")
        XCTAssertTrue(gatePasses(declared(600) + rects(1)), "84,000 are read")
        let path = ##"<path d="\##(String(repeating: "url(#a)", count: 40_000))"/>"##
        XCTAssertFalse(gatePasses(declared(500) + path), "70,000 in declarations and 40,000 in a path")
        XCTAssertTrue(gatePasses(declared(500) + rects(1)), "the 70,000 alone are read")
        XCTAssertTrue(gatePasses(path), "and so are the 40,000")
        let tools = ##"xmlns:cc="http://creativecommons.org/ns#" xmlns:xml="http://www.w3.org/XML/1998/namespace" xml:space="preserve""##
        XCTAssertNotNil(image(svg("<g \(tools)>\(rects(2))</g>")), "what tools declare draws")
    }

    /// SwiftDraw asks of each element whether its namespace is one it reads, at the element's start
    /// and at its end, and Swift hashes the whole address each time: an address of a megabyte over
    /// 19,000 elements took it twenty seconds. A namespace's address may be as long as an id.
    func test_rejectsANamespaceLongerThanAnyRealOne() {
        func declared(_ address: String, as name: String = "xmlns:p") -> String {
            ##"<g \##(name)="\##(address)">\##(rects(2))</g>"##
        }
        XCTAssertFalse(gatePasses(declared(String(repeating: "a", count: 1025))), "an address of 1,025 bytes")
        XCTAssertFalse(gatePasses(declared(String(repeating: "a", count: 1025), as: "xmlns")), "of a namespace with no prefix")
        XCTAssertFalse(gatePasses(declared(String(repeating: "é", count: 65))), "130 bytes that ASCII does not hold")
        XCTAssertNotNil(image(svg(declared("http://" + String(repeating: "a", count: 1017)))), "one of 1,024 bytes draws")
        XCTAssertNotNil(image(svg(declared(String(repeating: "é", count: 64)))), "and so does one of 128 bytes outside ASCII")
    }

    /// Swift compares and hashes a text that ASCII does not hold through a normalizer, which puts
    /// each run of combining marks in order, in time that grows with the square of the run. A
    /// reference named with 128 KB of them took `SVGSafetyCheck` four seconds and one of 900 KB
    /// thirty-seven, a class of them took SwiftDraw two and a half, and a selector seven. No more
    /// than thirty stand in a row in what a file names, in any language: Unicode's own limit for
    /// text that can be put in order as it streams.
    func test_rejectsMoreCombiningMarksInARowThanAnyRealTextHas() {
        // An acute above and a grave below by turns: the order a normalizer has to undo.
        func run(_ count: Int) -> String {
            String(String.UnicodeScalarView((0..<count).map { $0 % 2 == 0 ? "\u{301}" : "\u{316}" }))
        }
        func marks(_ count: Int) -> String {
            "a" + run(count)
        }
        let places: [(String, (String) -> String)] = [
            ("the name a fill refers to", { ##"<rect width="1" height="1" fill="url(#\##($0))"/>"## }),
            ("an attribute nothing reads", { ##"<rect width="1" height="1" data-x="\##($0)"/>"## }),
            ("an id", { ##"<g id="\##($0)"/>"## }),
            ("a class", { ##"<rect width="1" height="1" class="\##($0)"/>"## }),
            ("a link", { ##"<use xlink:href="#\##($0)"/>"## }),
            ("a style", { ##"<rect width="1" height="1" style="fill:url(#\##($0))"/>"## }),
            ("an attribute's name", { ##"<rect width="1" height="1" \##($0)="1"/>"## }),
            ("an element's name", { "<\($0)/>" }),
            ("a selector", { "<style>.\($0){fill:red}</style>" }),
            ("a namespace's address", { ##"<g xmlns:p="\##($0)"/>"## }),
            ("a prefix", { ##"<g xmlns:\##($0)="urn:x"/>"## }),
            ("an element's prefix that nothing declares", { "<\($0):g/>" }),
            ("an attribute's prefix that nothing declares", { ##"<rect width="1" height="1" \##($0):x="1"/>"## }),
        ]
        for (place, body) in places {
            XCTAssertFalse(gatePasses(body(marks(31)) + rects(1)), "31 marks in a row in \(place)")
            XCTAssertTrue(gatePasses(body(marks(30)) + rects(1)), "30 in \(place) are read")
        }
        func filled(_ name: String) -> String {
            ##"<rect width="1" height="1" fill="url(#\##(name))"/>"##
        }
        // The gate compares ids without their white space, of any kind.
        XCTAssertFalse(gatePasses(filled(marks(30) + "\u{A0}" + run(30))), "two runs of 30 with only a no-break space between")
        XCTAssertFalse(gatePasses(filled("a" + String(repeating: "&#769;&#790;", count: 16))), "32 written as character references")
        XCTAssertFalse(gatePasses(filled("a" + String(repeating: "%CC%81%CC%96", count: 16))), "32 written as percent escapes")
        // SwiftDraw takes the white space out of a `data:` address before it undoes its escapes.
        func linked(_ pairs: Int) -> String {
            ##"<use xlink:href="data:,#a\##(String(repeating: "%C C%81%C C%96", count: pairs))"/>"## + rects(1)
        }
        XCTAssertFalse(gatePasses(linked(16)), "32 in a data: link, each escape split by a space")
        XCTAssertTrue(gatePasses(linked(15)), "30 of them are read")
        // Three Tibetan vowel signs are no marks to Unicode, and each is two to a normalizer.
        XCTAssertFalse(gatePasses(filled("a" + String(repeating: "\u{F73}", count: 31))), "31 of a Tibetan sign that is two marks")
        // SwiftDraw takes a stylesheet's comments out before it reads it.
        let joined = marks(30) + "/**/\u{A0}" + run(30)
        XCTAssertFalse(gatePasses("<style>.x{fill:url(#\(joined))}</style>" + rects(1)), "two runs of 30 in a stylesheet's reference, a comment and a no-break space between")
        XCTAssertFalse(gatePasses("<style>.\(joined){fill:red}</style>" + rects(1)), "and in a selector")
        let named = "Tie\u{302}\u{301}ng_Vie\u{323}\u{302}t"
        let real = ##"<linearGradient id="\##(named)"><stop offset="0" stop-color="red"/></linearGradient>"##
            + ##"<rect width="5" height="5" fill="url(#\##(named))"/><g id="हिन्दी" class="اَلْعَرَبِيَّةُ">\##(rects(1))</g>"##
            + ##"<text y="5" font-size="2">Tie\##("\u{302}\u{301}")ng Vie\##("\u{323}\u{302}")t हिन्दी</text>"##
        XCTAssertNotNil(image(svg(real)), "Vietnamese written with its marks apart, Hindi and Arabic with its vowels draw")
    }

    /// A parser hashes the names of a tag's attributes as it hands them over, before the gate is
    /// asked anything: 79 attributes named with 49 KB of combining marks each took each check
    /// seventeen seconds and the app as it shipped twenty-seven. So the bytes outside ASCII in a
    /// tag, its values aside, are counted in the file's bytes.
    func test_rejectsATagWhoseNamesHoldAKilobyteOutsideASCII() {
        let long = String(repeating: "é", count: 513)
        XCTAssertFalse(gatePasses(##"<rect width="1" height="1" \##(long)="1"/>"##), "an attribute named with 1,026 bytes outside ASCII")
        XCTAssertFalse(gatePasses(##"<rect width="1" height="1" data-x='a > "b"' \##(long)="1"/>"##), "behind a value that holds a > and a quote")
        XCTAssertFalse(gatePasses("<\(long)/>" + rects(1)), "an element named with them")
        XCTAssertFalse(gatePasses(##"<g xmlns:\##(long)="urn:x"/>"## + rects(1)), "a prefix")
        let half = String(repeating: "é", count: 300)
        XCTAssertFalse(gatePasses(##"<rect width="1" height="1" a\##(half)="1" b\##(half)="2"/>"##), "two names of 600 bytes each")
        XCTAssertNotNil(image(svg(##"<rect width="5" height="5" \##(String(repeating: "é", count: 500))="1"/>"##)), "a name of 1,000 bytes draws")
        let label = ##"<rect width="5" height="5" xmlns:inkscape="urn:i" inkscape:label="\##(long)"/>"##
        XCTAssertNotNil(image(svg(label)), "and so do 1,026 bytes in a value")
        let text = ##"<text y="5" font-size="2">\##(String(repeating: "é", count: 100))</text><!-- \##(long) -->"##
        XCTAssertNotNil(image(svg(text + String(repeating: label, count: 3))), "in a text, in a comment and in three tags")
    }

    // MARK: - What SwiftDraw 0.30.0 newly draws (Remedia)

    // SwiftDraw 0.30.0 draws text along a path, markers, pattern tiles, dashes with an offset and
    // filters, and matches a stylesheet's selectors against every element, none of which 0.29.0
    // did. Fuzzed behind both checks on 2026-11-30, it stopped on a text path, did not return from
    // a dash of no length or a tile of no width, and took a gigabyte over a marker on a long path,
    // over rules times elements and over white space in a text. Each is drawn within a second when
    // `RemediaSVGGate` is not asked, and the first is put to the gate alone.

    /// A `<textPath>` stops SwiftDraw 0.30.0 where its path has a number it cannot place. A marker
    /// is drawn once for each vertex of each path that names it (3,000 shapes in one on a path of
    /// 3,000 points are nine million), and a pattern's tile once for each time it fits the shape:
    /// a tile 1e-39 wide under a rotation did not return. None is counted yet: each is refused.
    func test_rejectsATextOnAPath_AMarkerAndAPattern() {
        let onPath = ##"<path id="p" d="M0 5 L10 5"/><text><textPath xlink:href="#p">abc</textPath></text>"##
        XCTAssertFalse(gatePasses(onPath), "a text on a path")
        XCTAssertFalse(gatePasses("<text><TEXTPATH>abc</TEXTPATH></text>"), "in any capitals")
        let line = ##"<path d="M0 0 L5 5 L9 0" stroke="red" marker-mid="url(#m)"/>"##
        XCTAssertFalse(gatePasses(##"<marker id="m"><rect width="1" height="1"/></marker>"## + line), "a marker")
        XCTAssertFalse(gatePasses(##"<x:marker xmlns:x="urn:x" id="m"><rect width="1" height="1"/></x:marker>"## + line), "in another namespace")
        let tile = ##"<pattern id="t" width="1" height="1" patternUnits="userSpaceOnUse"><rect width="1" height="1"/></pattern>"##
        XCTAssertFalse(gatePasses(tile + ##"<rect width="10" height="10" fill="url(#t)"/>"##), "a pattern")
        XCTAssertNotNil(image(svg(line + ##"<text y="9" font-size="2">abc</text>"##)), "a text, and a path that names a marker the file has not, draw")
    }

    /// A filter is not drawn, as it was not before 0.30.0: there each filtered shape is a layer of
    /// its own, up to sixteen megapixels, and one blur took 1.6 s and 540 MB. The shape is.
    func test_drawsAShapeWithAFilter_withoutTheFilter() throws {
        let blurred = ##"<filter id="f"><feGaussianBlur stdDeviation="3"/></filter><rect x="4" y="4" width="2" height="2" fill="#f00" filter="url(#f)"/>"##
        let rendered = try XCTUnwrap(image(svg(blurred), maxPixelSize: 100))
        XCTAssertEqual(rgb(of: rendered, x: 50, y: 50), [255, 0, 0], "the square, not blurred")
        XCTAssertEqual(rgb(of: rendered, x: 30, y: 50), [0, 0, 0], "and nothing round it")
    }

    /// SwiftDraw 0.30.0 hands a list of dashes and its offset to Core Graphics, which cuts the
    /// whole outline into dashes whatever is in view: dashes of 0.05 on a line through a drawing
    /// scaled up took 927 MB, and a dash of no length or an offset of 3e38 did not return. What a
    /// list costs depends on the length of the outline, which is not counted here: every list is
    /// refused but "none".
    func test_rejectsEveryListOfDashes() {
        let shape = ##"<rect width="5" height="5" stroke="red""##
        XCTAssertFalse(gatePasses(shape + ##" stroke-dasharray="4, 2"/>"##), "in an attribute")
        XCTAssertFalse(gatePasses(shape + ##" style="stroke-dasharray:1 2 3"/>"##), "in a style")
        XCTAssertFalse(gatePasses(shape + ##" style="STROKE-DASHARRAY : 4"/>"##), "in any capitals, with a space before the colon")
        XCTAssertFalse(gatePasses("<style>.a{stroke:red;stroke-dasharray:4 2}</style>" + shape + ##" class="a"/>"##), "in a stylesheet")
        XCTAssertFalse(gatePasses(shape + ##" stroke-dasharray="none 1"/>"##), "none and a number")
        XCTAssertFalse(gatePasses(shape + ##" style="stroke-dasharray:none !important"/>"##), "none and a word")
        XCTAssertFalse(gatePasses(shape + ##" style="stroke-dasharray"/>"##), "a name with no value")
        let none = "<style>.a{stroke:red;stroke-dasharray:none}rect{stroke-dasharray: NONE ;fill:blue}</style>"
            + shape + ##" class="a" stroke-dasharray="none" style="stroke-dasharray:none"/>"## + shape + ##" stroke-dashoffset="3"/>"##
        XCTAssertNotNil(image(svg(none)), "none draws, and so does an offset with no list")
    }

    /// SwiftDraw 0.30.0 keeps about 260 bytes for each white space of a text while it lays the
    /// text out: two million of them took 524 MB. Sixteen count as one character.
    func test_rejectsWhiteSpaceByTheHundredThousandInAText() {
        func text(_ spaces: Int) -> String {
            ##"<text y="5" font-size="2">a\##(String(repeating: " ", count: spaces))b</text>"##
        }
        XCTAssertFalse(gatePasses(text(400_000)), "400,000 spaces in a text")
        XCTAssertFalse(gatePasses(String(repeating: text(1_000), count: 400)), "and in 400 texts")
        XCTAssertFalse(gatePasses(##"<text y="5" font-size="2">\##(String(repeating: "<tspan>a\(String(repeating: " ", count: 100))</tspan>", count: 3_000))</text>"##), "a hundred at a time")
        XCTAssertNotNil(image(svg(text(2_000) + String(repeating: text(40), count: 50))), "the indentation a tool writes draws")
    }

    /// SwiftDraw 0.30.0 holds every element against every rule that could pick it, a step of the
    /// selector at a time, and keeps what it found: 4,900 rules for one class over 3,000 shapes
    /// took nine seconds, and 1,000 selectors of seven steps over 9,000 shapes a gigabyte. A
    /// selector counts by its length, against the shapes it is held against, to two million.
    func test_rejectsRulesTimesElementsThatTheMatcherGoesThrough() {
        let shapes = String(repeating: ##"<rect class="a" width="1" height="1"/>"##, count: 3_000)
        let rules = String(repeating: ".a{fill:red}", count: 1_000)
        XCTAssertFalse(gatePasses("<style>\(rules)</style>" + shapes), "1,000 rules for one class over 3,000 shapes")
        let deep = (0..<300).map { "g g g g .c\($0) > rect:not(.x) ~ *{fill:red}" }.joined()
        XCTAssertFalse(gatePasses("<style>\(deep)</style><g><g><g><g>\(rects(1_000))</g></g></g></g>"), "300 selectors of seven steps over 1,000")
        let listed = String(repeating: ".a,", count: 999) + ".a"
        XCTAssertFalse(gatePasses("<style>\(listed){fill:red}</style>" + shapes), "1,000 selectors in one list")
        XCTAssertFalse(gatePasses("<style>\(String(repeating: "*{fill:red}", count: 1_000))</style>" + shapes), "1,000 rules for every element")
        XCTAssertFalse(gatePasses("<style>@media x{}\(rules)</style>" + shapes), "after a rule the matcher passes over")
        let siblings = String(repeating: "*~*~*~*~*~*{fill:red}", count: 150)
        XCTAssertFalse(gatePasses("<style>\(siblings)</style>" + rects(1_000)), "150 selectors of six steps among siblings over 1,000")
        // SwiftDraw splits, searches or rewrites the whole attribute for each such rule.
        let long = ##"<rect data-x="\##(String(repeating: "a ", count: 500))" width="1" height="1"/>"##
        XCTAssertFalse(gatePasses(##"<style>[data-x~="b"]{fill:red}</style>"## + long), "a selector that asks for a word of an attribute")
        XCTAssertFalse(gatePasses(##"<style>[data-x*="b"]{fill:red}</style>"## + long), "for a part of one")
        XCTAssertFalse(gatePasses(##"<style>[data-x="b" i]{fill:red}</style>"## + long), "in any capitals")
        XCTAssertFalse(gatePasses(##"<style>[data-x="b"I ]{fill:red}</style>"## + long), "with no space before the letter")
        XCTAssertNotNil(image(svg(##"<style>[data-x^="a"],[data-x$="a"],[data-x|="a"],[data-xi],[data-x=i]{fill:red}</style>"## + long)), "how one begins or ends draws")
        // A brace in a quote opens and closes nothing, and a quote ends at a line end for SwiftDraw.
        let quoted = String(repeating: ##"g[x="{"] *{fill:red}"##, count: 1_000)
        XCTAssertFalse(gatePasses("<style>\(quoted)</style>" + shapes), "1,000 rules with a brace in a quote")
        XCTAssertFalse(gatePasses("<style>.a{content:\"x\n} g g *{fill:red}</style>" + rects(1)), "a quote that a line end closes")
        let classes = (0..<100).map { ".cls-\($0){fill:#f00;stroke:#000}" }.joined(separator: "\n")
        let drawn = (0..<500).map { ##"<rect class="cls-\##($0 % 100)" width="1" height="1"/>"## }.joined()
        XCTAssertNotNil(image(svg("<style>\(classes)</style>" + drawn)), "a hundred classes over five hundred shapes draw")
        // A rule for a class is held against the shapes of that class alone.
        let each = (0..<1_000).map { ".c\($0){fill:red}" }.joined()
        let own = (0..<3_000).map { ##"<rect class="c\##($0 % 1_000)" width="1" height="1"/>"## }.joined()
        XCTAssertTrue(gatePasses("<style>\(each)</style>" + own), "1,000 rules, each for a class of its own, over 3,000 shapes")
    }

    /// SwiftDraw 0.30.0 passes over a pseudo-class's round brackets to the ")" whatever quotes
    /// stand between, and takes any of Unicode's white space before an "i": a selector is judged
    /// by its bytes, in a quote or out of one. None of these is drawn: the first did not return.
    func test_rejectsASelectorThatHidesWhatItAsksBehindAQuote() {
        let long = ##"<path d="M0 0L9 9" stroke="red" lang="\##(String(repeating: "a", count: 100_000))"/>"##
        let part = String(repeating: ##"*:x(")[lang*="\##(String(repeating: "a", count: 2_000))b"]:z("){fill:red}"##, count: 10)
        XCTAssertFalse(gatePasses("<style>\(part)</style>" + long), "a part of an attribute, asked for between two quotes in round brackets")
        XCTAssertFalse(gatePasses(##"<style>*:x(')[lang~="y"]:z('){fill:red}</style>"## + long), "a word of one")
        XCTAssertFalse(gatePasses(##"<style>*:x(")[lang="A" i]:z("){fill:red}</style>"## + long), "in any capitals")
        for space in ["\u{A0}", "\u{2003}", "\u{3000}"] {
            XCTAssertFalse(gatePasses("<style>*[lang=\"a\"\(space)i]{fill:red}</style>" + long), "an i after white space that is not ASCII")
            XCTAssertFalse(gatePasses("<style>*[lang=\"a\" i\(space)]{fill:red}</style>" + long), "and before it")
        }
        XCTAssertTrue(gatePasses(##"<style>rect:not(.x),rect:nth-child(2),[data-x=i],[data-xi]{fill:red}</style>"## + rects(2)), "round brackets and a name that ends in i are read")
    }

    /// A step among siblings weighs eight bytes: the same selectors with steps among descendants pass.
    func test_weighsAStepAmongSiblingsAsEightBytes() {
        func rules(_ step: String) -> String {
            "<style>" + String(repeating: ["*", "*", "*", "*", "*", "*"].joined(separator: step) + "{fill:red}", count: 150) + "</style>"
        }
        XCTAssertTrue(gatePasses(rules(" ") + rects(1_000)), "150 selectors of six steps among descendants over 1,000")
        XCTAssertFalse(gatePasses(rules("+") + rects(1_000)), "the next sibling")
        XCTAssertFalse(gatePasses(rules("~") + rects(1_000)), "any later sibling")
    }

    /// A list of dashes is found however it reaches a shape, and a declaration in a `style`
    /// attribute ends at a ";" alone.
    func test_rejectsAListOfDashes_whereverItIsWritten() {
        let shape = ##"<rect width="5" height="5" stroke="red""##
        XCTAssertFalse(gatePasses("<style>rect{stroke-dash/**/array:1 1}</style>" + shape + "/>"), "a name a comment splits")
        XCTAssertFalse(RemediaSVGGate.passes(doctyped(##"<!ATTLIST rect stroke-dasharray CDATA "1 1">"##, shape + "/>")), "a default attribute")
        XCTAssertFalse(gatePasses(shape + ##" style="stroke-dasharray:none}1 1"/>"##), "a brace in a style attribute ends nothing")
    }

    // MARK: - The legal screen (Remedia)

    /// The legal screen names the SwiftDraw the app links, which the lock file says: a bump changes both.
    func test_theLegalScreen_namesTheSwiftDrawTheAppLinks() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let lock = root.appendingPathComponent("Remedia.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved")
        let file = try JSONSerialization.jsonObject(with: Data(contentsOf: lock)) as? [String: Any]
        let pin = (file?["pins"] as? [[String: Any]])?.first { $0["identity"] as? String == "swiftdraw" }
        let version = try XCTUnwrap((pin?["state"] as? [String: Any])?["version"] as? String, "the lock file's SwiftDraw")
        let line = OpenSourceLicenses.entries.first { $0.name == "SwiftDraw" }?.summary ?? ""

        XCTAssertTrue(line.contains("SwiftDraw \(version),"), "the legal screen names another SwiftDraw than \(version)")
    }
}
