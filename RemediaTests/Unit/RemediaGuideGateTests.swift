// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

//
//  RemediaGuideGateTests.swift
//  RemediaTests
//
//  A guide whose prolog declares anything of its own is refused before XMLParser reads it; a
//  guide with a plain DOCTYPE line, or none, is read as before.
//

import XCTest
@testable import Remedia

final class RemediaGuideGateTests: XCTestCase {

    private let body = """
    <tv generator-info-name="test">
      <channel id="one"><display-name>One</display-name></channel>
      <programme start="20260101120000 +0000" stop="20260101130000 +0000" channel="one">
        <title>News</title>
      </programme>
    </tv>
    """

    private func parse(_ xml: String) async throws -> XMLTVParser.ParseResult {
        try await XMLTVParser().parse(data: Data(xml.utf8))
    }

    private func assertRefused(_ xml: String, file: StaticString = #filePath, line: UInt = #line) async {
        XCTAssertFalse(RemediaGuideGate.passes(Data(xml.utf8)), "the gate let it through", file: file, line: line)
        do {
            _ = try await parse(xml)
            XCTFail("a guide the gate refuses was read", file: file, line: line)
        } catch {}
    }

    func test_aGuideWithAPlainDoctypeLine_orNone_isRead() async throws {
        let heads = [
            "",
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n",
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE tv SYSTEM \"xmltv.dtd\">\n",
            "\u{FEFF}<?xml version=\"1.0\"?>\r\n<!-- made by a grabber -->\r\n<!DOCTYPE tv SYSTEM 'http://example.com/a[b].dtd'>\n",
            "<!DOCTYPE tv PUBLIC \"-//XMLTV//DTD\" \"xmltv.dtd\" >",
            "  \n<?xml-stylesheet href=\"x.xsl\"?><!DOCTYPE tv>"
        ]
        for head in heads {
            XCTAssertTrue(RemediaGuideGate.passes(Data((head + body).utf8)), head)
            let result = try await parse(head + body)
            XCTAssertEqual(result.channels.count, 1, head)
            XCTAssertEqual(result.programs["one"]?.count, 1, head)
        }
    }

    func test_aGuideWithAnInternalSubset_isRefused() async {
        await assertRefused("<?xml version=\"1.0\"?><!DOCTYPE tv [<!ENTITY a \"aaaa\">]>" + body)
        await assertRefused("<!DOCTYPE tv SYSTEM \"xmltv.dtd\" [ ]>" + body)
        await assertRefused("<!DOCTYPE tv [<!ATTLIST tv x (a|b) \"a\">]>" + body)
    }

    func test_anyOtherDeclarationBeforeTheGuide_isRefused() async {
        await assertRefused("<!ENTITY a \"aaaa\">" + body)
        await assertRefused("<!DOCTYPE tv><!DOCTYPE tv>" + body)
        await assertRefused("<!-- open comment" + body)
        await assertRefused("<!DOCTYPE tv SYSTEM \"never closed" + body)
        await assertRefused("<!doctype tv [<!ENTITY a \"a\">]>" + body)
        await assertRefused("<![CDATA[x]]>" + body)
        await assertRefused("<!DOCTYPE tv PUBLIC '-//a[' 'b' [<!ENTITY a \"a\">]>" + body)
    }

    func test_aGuideNotInAnASCIIFamilyEncoding_isRefused() {
        let utf16 = ("<?xml version=\"1.0\" encoding=\"UTF-16\"?>" + body).data(using: .utf16)!
        XCTAssertFalse(RemediaGuideGate.passes(utf16))
        XCTAssertFalse(RemediaGuideGate.passes(Data()))
        XCTAssertFalse(RemediaGuideGate.passes(Data("text before".utf8) + Data(body.utf8)))
        // UTF-16 with no byte-order mark: the parser reads it by its first bytes, which hold NULs.
        XCTAssertFalse(RemediaGuideGate.passes(("<!DOCTYPE tv [<!ENTITY a \"a\">]>" + body).data(using: .utf16LittleEndian)!))
        XCTAssertFalse(RemediaGuideGate.passes(body.data(using: .utf16LittleEndian)!))
        XCTAssertFalse(RemediaGuideGate.passes(body.data(using: .utf16BigEndian)!))
    }

    func test_aDeclaredEncodingTheGateCannotReadAsASCII_isRefused_andTheUsualOnesPass() {
        for name in ["UTF-7", "IBM037", "UTF-16", "ucs-4", "shift_jis"] {
            XCTAssertFalse(RemediaGuideGate.passes(Data(("<?xml version=\"1.0\" encoding=\"\(name)\"?>" + body).utf8)), name)
        }
        for name in ["UTF-8", "utf8", "US-ASCII", "ISO-8859-1", "iso-8859-15", "windows-1252", "latin1", "KOI8-R", "ISO_8859-1", "EUC-JP"] {
            XCTAssertTrue(RemediaGuideGate.passes(Data(("<?xml version='1.0' encoding='\(name)' ?>" + body).utf8)), name)
        }
    }
}
