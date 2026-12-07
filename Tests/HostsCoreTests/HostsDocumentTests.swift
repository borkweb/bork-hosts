import Testing
@testable import HostsCore

struct HostsDocumentTests {
    static let stockMacHosts = """
    ##
    # Host Database
    #
    # localhost is used to configure the loopback interface
    # when the system is booting.  Do not change this entry.
    ##
    127.0.0.1\tlocalhost
    255.255.255.255\tbroadcasthost
    ::1             localhost

    """

    @Test(arguments: [
        "127.0.0.1 localhost\n", "a\r\nb\r\n", "x", "", "  # c\n\n1.1.1.1\ta  b # n\n",
        "a\rb\n", "caf\u{E9} \u{2603}\r\n\r\n", stockMacHosts,
        "x\n# BEGIN: bork-hosts \t\r\n1.1.1.1 a\n# END: bork-hosts  \r\ntail", "# END: bork-hosts\n# BEGIN: bork-hosts", "# BEGIN: bork-hosts\r",
    ])
    func roundTripIsByteExact(_ s: String) {
        #expect(HostsDocument(s).text == s)
    }

    struct StateRow: CustomTestStringConvertible, Sendable {
        let name: String
        let interior: String
        let ip: String
        let hostname: String
        let expected: LineState
        var testDescription: String { name }
    }

    static let stateRows: [StateRow] = [
        StateRow(name: "active line is on", interior: "192.0.2.10 example.com\n", ip: "192.0.2.10", hostname: "example.com", expected: .on),
        StateRow(name: "commented line is off", interior: "# 192.0.2.10 example.com\n", ip: "192.0.2.10", hostname: "example.com", expected: .off),
        StateRow(name: "tight comment with tab is off", interior: "#192.0.2.10\texample.com\n", ip: "192.0.2.10", hostname: "example.com", expected: .off),
        StateRow(name: "absent line is missing", interior: "127.0.0.1 localhost\n", ip: "192.0.2.10", hostname: "example.com", expected: .missing),
        StateRow(name: "hostname match ignores case", interior: "192.0.2.10 Example.COM\n", ip: "192.0.2.10", hostname: "example.com", expected: .on),
        StateRow(name: "multi-hostname line never matches", interior: "192.0.2.10 a.com b.com\n", ip: "192.0.2.10", hostname: "a.com", expected: .missing),
        StateRow(name: "IPv6 matches", interior: "::1 localhost\n", ip: "::1", hostname: "localhost", expected: .on),
        StateRow(name: "IPv6 case is one identity", interior: "FE80::1 a.com\n", ip: "fe80::1", hostname: "a.com", expected: .on),
        StateRow(name: "prose comment does not match", interior: "# 192.0.2.10 is the sandbox\n", ip: "192.0.2.10", hostname: "is", expected: .missing),
        StateRow(name: "enabled copy beats commented copy", interior: "# 1.1.1.1 a\n1.1.1.1 a\n", ip: "1.1.1.1", hostname: "a", expected: .on),
        StateRow(name: "same hostname, other IP is missing", interior: "1.1.1.2 a\n", ip: "1.1.1.1", hostname: "a", expected: .missing),
    ]

    @Test(arguments: stateRows)
    func stateTable(_ row: StateRow) {
        #expect(HostsDocument(blk(row.interior)).state(of: HostLine(ip: row.ip, hostname: row.hostname)) == row.expected)
    }

    @Test(arguments: [
        ("# 127.0.0.1 localhost\n", false), ("# the word localhost here\n", false),
        ("1.1.1.1 notlocalhost\n", false), ("", false), ("127.0.0.1 localhost foo\n", true),
        ("::1 foo LocalHost\n", true), (stockMacHosts, true),
    ])
    func hasEnabledLocalhost(_ s: String, _ expected: Bool) {
        #expect(HostsDocument(s).hasEnabledLocalhost == expected)
    }
}

struct DisplayLinesTests {
    @Test func displayLinesFlagCommentsAndEntries() {
        let d = HostsDocument("# banner\n127.0.0.1 localhost\n  # 10.0.0.1 x.com\r\n10.0.0.1 a b\nlast")
        let lines = d.displayLines
        #expect(lines.map(\.text) == ["# banner", "127.0.0.1 localhost", "  # 10.0.0.1 x.com", "10.0.0.1 a b", "last"])
        #expect(lines.map(\.isComment) == [true, false, true, false, false])
        #expect(lines.map(\.isEnabledEntry) == [false, true, false, true, false])
        #expect(lines[2].entryKey == HostsDocument.entryKey(for: HostLine(ip: "10.0.0.1", hostname: "X.com")))
        #expect(lines[3].entryKey == nil, "multi-name lines are never matched")
    }
}
