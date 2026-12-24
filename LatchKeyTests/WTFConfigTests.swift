//
//  WTFConfigTests.swift
//  LatchKeyTests
//

import Testing
@testable import LatchKey

@Suite("WTF config parsing")
struct WTFConfigTests {
    private let sample = """
    SET portal "US"
    SET accountName "player@example.com"
    SET graphicsQuality "6"
    """

    @Test("Reads a value by key")
    func readsValue() {
        let config = WTFConfig(text: sample)
        #expect(config.value(for: "portal") == "US")
        #expect(config.value(for: "accountName") == "player@example.com")
    }

    @Test("Key lookup is case-insensitive")
    func caseInsensitiveLookup() {
        let config = WTFConfig(text: sample)
        #expect(config.value(for: "PORTAL") == "US")
    }

    @Test("Returns nil for an absent key")
    func absentKey() {
        let config = WTFConfig(text: sample)
        #expect(config.value(for: "missing") == nil)
    }

    @Test("Setting an existing key replaces it in place and changes nothing else")
    func replacesInPlace() {
        var config = WTFConfig(text: sample)
        config.set("portal", to: "trinity.actual.battle.net")
        #expect(config.value(for: "portal") == "trinity.actual.battle.net")
        // Other keys untouched.
        #expect(config.value(for: "accountName") == "player@example.com")
        #expect(config.value(for: "graphicsQuality") == "6")
        // Line count is unchanged — replaced, not appended.
        #expect(config.text.split(separator: "\n").count == 3)
    }

    @Test("Setting a new key appends one line")
    func appendsNewKey() {
        var config = WTFConfig(text: sample)
        config.set("newKey", to: "42")
        #expect(config.value(for: "newKey") == "42")
        #expect(config.text.split(separator: "\n").count == 4)
    }

    @Test("A trailing space after the value is tolerated")
    func toleratesTrailingSpace() {
        let config = WTFConfig(text: "SET portal \"US\" ")
        #expect(config.value(for: "portal") == "US")
    }

    @Test("Blank and unrecognized lines are preserved")
    func preservesOtherLines() {
        let text = """
        # a comment
        SET portal "US"

        garbage line
        """
        var config = WTFConfig(text: text)
        config.set("portal", to: "EU")
        let result = config.text
        #expect(result.contains("# a comment"))
        #expect(result.contains("garbage line"))
        #expect(config.value(for: "portal") == "EU")
    }

    @Test("Rendered text ends with a newline")
    func rendersTrailingNewline() {
        var config = WTFConfig()
        config.set("portal", to: "US")
        #expect(config.text.hasSuffix("\n"))
    }

    @Test("An empty config renders as empty, not a lone newline")
    func emptyRendersEmpty() {
        #expect(WTFConfig().text.isEmpty)
    }

    @Test("A value containing a quote is read up to the closing quote")
    func readsValueWithInnerQuote() {
        let config = WTFConfig(text: "SET motd \"say \"hi\"\"\n")
        #expect(config.value(for: "motd") == "say \"hi\"")
    }

    @Test("Setting the portal keeps every other line of a real-looking config")
    func setPortalRoundTrip() {
        var config = WTFConfig(text: sample + "\n")
        config.set("portal", to: "trinity.actual.battle.net")
        #expect(config.text == """
        SET portal "trinity.actual.battle.net"
        SET accountName "player@example.com"
        SET graphicsQuality "6"
        """ + "\n")
    }
}
