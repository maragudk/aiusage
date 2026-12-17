/// What the command line asks for.
enum Invocation: Equatable {
    /// Print the usage text.
    case help
    /// Show the providers with these IDs, each listed once. Empty means every provider. The output keeps the
    /// providers' own order, whatever the order of the names.
    case show(named: [String])
    /// An argument that isn't a provider name or a help flag.
    case badArgument(String)

    static let usage = """
        Usage: aiusage [claude] [codex] [antigravity | agy]

        Prints how much of each subscription limit you have used, with when it resets, for Claude, Codex and
        Antigravity. Without arguments, it prints every provider.

        Exit status: 0 when every provider shown worked, 1 when one failed or a named provider isn't set up or
        logged in, and 2 for an unknown argument. A provider you didn't name that isn't set up or logged in
        doesn't count as failed.

        """

    /// Parses the arguments after the command name. A help flag wins over everything else.
    init(arguments: [String]) {
        if arguments.contains(where: { $0 == "-h" || $0 == "--help" }) {
            self = .help
            return
        }
        var named: [String] = []
        for argument in arguments {
            let id: String
            switch argument {
            case "claude", "codex", "antigravity":
                id = argument
            case "agy": // The name of the Antigravity CLI.
                id = "antigravity"
            default:
                self = .badArgument(argument)
                return
            }
            if !named.contains(id) {
                named.append(id)
            }
        }
        self = .show(named: named)
    }
}
