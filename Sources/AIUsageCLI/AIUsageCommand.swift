import AIUsageKit
import Foundation

/// `aiusage`: prints the usage of every provider the menu bar app shows, for agents and shells.
///
/// It fetches each provider once, at the same time, and keeps no state between runs. When a Codex or Antigravity
/// login has expired, it lets that tool refresh the login and tries once more.
@main
enum AIUsageCommand {
    /// Sent in Codex's User-Agent and its app server's client info.
    static let version = "cli"

    static func main() async {
        switch Invocation(arguments: Array(CommandLine.arguments.dropFirst())) {
        case .help:
            print(Invocation.usage, terminator: "")
            exit(0)
        case .badArgument(let argument):
            FileHandle.standardError.write(Data("aiusage: unknown argument \"\(argument)\"\n\n\(Invocation.usage)".utf8))
            exit(2)
        case .show(let named):
            let providers: [any UsageProvider] = [
                ClaudeProvider(),
                CodexProvider(version: version),
                AntigravityProvider(),
            ]
            let report = await UsageCheck.run(providers: providers, named: named)
            print(report.text(now: Date()), terminator: "")
            exit(report.exitStatus)
        }
    }
}
