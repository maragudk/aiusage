import Foundation

/// The OAuth login that the Antigravity CLI (`agy`) stores. Read-only: never refreshed or written here.
///
/// `agy` keeps it in the login Keychain as a generic password with service `gemini`, or in a token file instead.
/// agy 1.6 uses the account `antigravity-unified` and the file `antigravity-oauth-token-unified`; older versions
/// use `antigravity` and `antigravity-oauth-token`. See `locations(home:)`.
///
/// The value is `go-keyring-base64:` and then base64 of JSON in the shape of Go's `oauth2.Token`:
/// `{"auth_method": …, "token": {"access_token", "token_type", "refresh_token", "expiry"}}`, where `expiry` is
/// RFC 3339. agy 1.6 adds `"unified": true`, which isn't read here. The token file holds the same JSON.
struct AntigravityCredentials: Sendable, Equatable {
    static let keychainService = "gemini"
    static let notLoggedInMessage = "No Antigravity login found. Run agy and log in first."
    private static let keyringPrefix = "go-keyring-base64:"
    /// The hex encoding that older versions of the Go keyring library wrote.
    private static let legacyKeyringPrefix = "go-keyring-encoded:"

    let accessToken: String
    /// When the access token expires, or nil if the stored login doesn't say.
    let expiresAt: Date?

    func isExpired(at now: Date) -> Bool {
        guard let expiresAt else {
            return false
        }
        return now >= expiresAt
    }

    /// The credentials from the Keychain value or token file, with or without the `go-keyring-base64:` prefix.
    static func parse(_ data: Data) throws(UsageError) -> AntigravityCredentials {
        var text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix(keyringPrefix) {
            guard let decoded = Data(base64Encoded: String(text.dropFirst(keyringPrefix.count))) else {
                throw .notLoggedIn(notLoggedInMessage)
            }
            text = String(decoding: decoded, as: UTF8.self)
        } else if text.hasPrefix(legacyKeyringPrefix) {
            guard let decoded = KeychainPassword.hexDecoded(Data(text.dropFirst(legacyKeyringPrefix.count).utf8)) else {
                throw .notLoggedIn(notLoggedInMessage)
            }
            text = String(decoding: decoded, as: UTF8.self)
        }
        guard let stored = try? JSONDecoder().decode(Stored.self, from: Data(text.utf8)),
              let token = stored.token ?? stored.bare,
              let accessToken = token.accessToken, !accessToken.isEmpty
        else {
            throw .notLoggedIn(notLoggedInMessage)
        }
        // Go writes the zero time, year 1, for a token without an expiry.
        let expiresAt = token.expiry.flatMap(ISO8601.date(from:)).flatMap { $0.timeIntervalSince1970 > 0 ? $0 : nil }
        return AntigravityCredentials(accessToken: accessToken, expiresAt: expiresAt)
    }

    /// Where one version of `agy` keeps its login: a Keychain account, and the file it uses instead of the Keychain.
    struct Location: Sendable, Equatable {
        let keychainAccount: String
        let tokenFile: URL
        /// Whether this is where agy 1.6 and later keep their unified login.
        let isUnified: Bool
    }

    /// Where a stored login was read from.
    enum Store: Sendable, Equatable {
        case keychain
        case tokenFile
    }

    /// A stored login and where it was read from.
    struct StoredLogin: Sendable, Equatable {
        let data: Data
        let store: Store
        /// Whether it was read from where agy 1.6 and later keep their unified login.
        let isUnified: Bool
    }

    /// The places `agy` keeps its login, newest version first.
    ///
    /// An `agy` that has been updated can leave the older login behind, and the newer `agy` doesn't refresh it,
    /// so the newer location wins.
    static func locations(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [Location] {
        let directory = home.appending(path: ".gemini/antigravity-cli", directoryHint: .isDirectory)
        return [
            Location(keychainAccount: "antigravity-unified", tokenFile: directory.appending(path: "antigravity-oauth-token-unified"), isUnified: true),
            Location(keychainAccount: "antigravity", tokenFile: directory.appending(path: "antigravity-oauth-token"), isUnified: false),
        ]
    }

    /// The stored login from the first location that has one: its Keychain item, or else its token file.
    ///
    /// The Keychain is read with `KeychainPassword`. A Keychain error other than a missing item stops the search, so a
    /// denied or timed-out read never falls back to an older login.
    static func read(
        locations: [Location] = locations(),
        run: Command.Runner = Command.run
    ) async throws(UsageError) -> StoredLogin {
        for location in locations {
            do {
                let data = try await KeychainPassword.read(
                    service: keychainService,
                    account: location.keychainAccount,
                    notFoundMessage: notLoggedInMessage,
                    run: run
                )
                return StoredLogin(data: data, store: .keychain, isUnified: location.isUnified)
            } catch .notLoggedIn {
                if let data = try? Data(contentsOf: location.tokenFile) {
                    return StoredLogin(data: data, store: .tokenFile, isUnified: location.isUnified)
                }
            }
        }
        throw .notLoggedIn(notLoggedInMessage)
    }

    private struct Stored: Decodable {
        let token: Token?
        /// The token fields at the top level, for a file that holds only the token.
        let bare: Token?

        enum CodingKeys: String, CodingKey {
            case token
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            token = container.lenient(Token.self, forKey: .token)
            bare = try? Token(from: decoder)
        }
    }

    private struct Token: Decodable {
        let accessToken: String?
        let expiry: String?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case expiry
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            accessToken = container.lenient(String.self, forKey: .accessToken)
            expiry = container.lenient(String.self, forKey: .expiry)
        }
    }
}
