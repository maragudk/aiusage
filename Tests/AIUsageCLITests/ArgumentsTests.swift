import Testing

@testable import AIUsageCLI

struct ArgumentsTests {
    @Test
    func `no arguments shows every provider`() {
        #expect(Invocation(arguments: []) == .show(named: []))
    }

    @Test(arguments: [
        (["claude"], ["claude"]),
        (["codex"], ["codex"]),
        (["antigravity"], ["antigravity"]),
        (["agy"], ["antigravity"]),
        (["codex", "agy"], ["codex", "antigravity"]),
        (["agy", "claude"], ["antigravity", "claude"]),
        (["agy", "antigravity", "agy"], ["antigravity"]),
    ])
    func `names select providers by ID, with agy for antigravity, once each`(arguments: [String], expected: [String]) {
        #expect(Invocation(arguments: arguments) == .show(named: expected))
    }

    @Test(arguments: [["-h"], ["--help"], ["claude", "--help"], ["bogus", "-h"]])
    func `help wins over everything else`(arguments: [String]) {
        #expect(Invocation(arguments: arguments) == .help)
    }

    @Test(arguments: [
        (["bogus"], "bogus"),
        (["claude", "gemini"], "gemini"),
        (["Claude"], "Claude"),
        (["--json"], "--json"),
        ([""], ""),
    ])
    func `anything else is a bad argument`(arguments: [String], bad: String) {
        #expect(Invocation(arguments: arguments) == .badArgument(bad))
    }
}
