# AIUsage

A macOS menu bar app that shows how much of your AI subscription limits you have used, for Claude, OpenAI Codex and the Antigravity CLI.

![AIUsage panel showing Claude weekly and Fable usage, and Codex weekly usage](docs/screenshot.png)

## What it shows

The menu bar item shows three numbers: the percentage of your weekly limit that you have used for Claude, Codex and Gemini (through Antigravity), always in that order, such as `86 42 17`. Each number has two characters and no percent sign. Values below 10 have a leading zero (`09`), and 100 or more show `XX`. A provider without a number shows `--`, so the item keeps the same width. It is plain text in the menu bar's own colour, and VoiceOver reads the real numbers, such as "Claude weekly usage 86%, Codex weekly usage 100%, Gemini weekly usage not available". The app has no Dock icon. Click the numbers to open a small panel with one section per provider. Option-click them, and the panel also shows when the numbers were last updated, a "Launch at login" checkbox and a "Quit" button. When no provider is set up, a normal click shows them too. Cmd-Q quits the app only while the "Quit" button shows.

Each number keeps showing the latest value after an error, such as a 429, a network problem, a Keychain problem or an expired token, even when the panel dims or hides its rows. A provider shows `--` only when it is not set up, when the app has not fetched a number for it yet in this session, or when its last response had no weekly limit. With nothing to show, the item reads `-- -- --`. Each number is the provider's overall weekly limit only: for Claude the "Weekly" limit, not "Fable" or other model limits; for Codex the weekly window of your plan, not code review; and for Antigravity the Gemini weekly limit.

Each limit has a row with:

- its name, such as "Weekly", "Fable" or "5-hour", or for Antigravity the model group and the window, such as "Gemini · 5-hour"
- the percentage used, with a bar coloured by severity
- when it resets, both relative ("in 2d 4h") and absolute ("Fri 21:00")

The panel shows every limit that the API returns, so a new window, such as a 5-hour limit, appears without a code change. The bar colour comes from the API's severity when it has one. When it doesn't, the bar turns orange at 75% and red at 90%.

The app refreshes every 2 minutes, so it asks each provider at most once every 2 minutes. Opening the panel doesn't refresh. The panel has no Refresh button. After HTTP 429 or 5xx responses, the app waits before it asks again, from 5 minutes up to an hour, or as long as the server's `Retry-After` header says.

## Providers

### Claude

The app calls `GET https://api.anthropic.com/api/oauth/usage`, the undocumented endpoint that [claudeusage](https://github.com/maragubot/claudeusage) also uses. It authenticates with the OAuth token that Claude Code keeps in the login Keychain, in the item `Claude Code-credentials`. You must be logged in to Claude Code with a Claude subscription.

If the token has expired, the panel tells you to open Claude Code, which refreshes the token.

### Codex

The app calls `GET https://chatgpt.com/backend-api/wham/usage` with the ChatGPT login that the Codex CLI keeps in `~/.codex/auth.json` (or `$CODEX_HOME/auth.json`). The app looks for the CLI at `~/.local/bin/codex`, `/opt/homebrew/bin/codex` and `/usr/local/bin/codex`. If it can't find `auth.json` or the CLI, it hides the Codex section.

If the Codex login has expired, the panel shows a "Refresh Codex login" button. When you click it:

1. The app starts `codex app-server` and asks it to refresh its own token (`account/read` with `refreshToken: true`). This doesn't use any of your Codex usage.
2. If the usage endpoint still rejects the login after that, the app runs `codex login`, which opens the sign-in page in your browser.

In the app, neither step runs unless you click the button. The [`aiusage` command](#command-line-tool) runs the first step on its own, and never the second.

### Antigravity

The app authenticates with the OAuth token that `agy` keeps in the login Keychain, in a generic password with the service `gemini`. `agy` 1.6 and later use the account `antigravity-unified`, and keep the token in `~/.gemini/antigravity-cli/antigravity-oauth-token-unified` instead when they don't use the Keychain. The app reads that item, or else that file. If neither exists, it reads the login of older versions: the account `antigravity`, or else `~/.gemini/antigravity-cli/antigravity-oauth-token`, where those versions keep the token when `SSH_TTY` is set.

With the login of `agy` 1.6 and later, the app calls `GET https://aicode.googleapis.com/v1alpha/remote:getUserQuotaSummary`, the undocumented endpoint that `agy usage` uses. With the login of older versions, it calls `POST https://daily-cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary`, which those versions use. For the newer login, that older endpoint answers with one bucket per model and no limits.

The app sends the User-Agent of Antigravity's own client, because both endpoints answer other clients with HTTP 403. If the older endpoint answers the app with `SUBSCRIPTION_REQUIRED` too, the panel says that Google reports no Antigravity subscription for the account.

The app looks for the CLI at `~/.local/bin/agy`, `/opt/homebrew/bin/agy` and `/usr/local/bin/agy`. If it finds neither the CLI nor a token file, it hides the Antigravity section.

The panel shows a row for each model group and window, such as "Gemini · 5-hour" and "Gemini · Weekly". The percentage is the part of the quota that you have used. A new group appears without a code change. The panel doesn't show disabled limits, and it doesn't show the limits for third-party models, such as Claude and GPT, that Antigravity also offers. It recognises those by their limit IDs, which start with `3p-`.

Google's API leaves out a value when it is zero, so a limit without a remaining fraction is fully used. The panel shows such a limit as 100% if it has a window or a reset time, and skips it otherwise. If no limit in an answer has a window or a reset time, the panel says "Antigravity returned no usage limits." instead of showing rows that mean nothing.

The access token lasts one hour, and `agy` renews it only while it runs. The app doesn't renew it, because that would need Antigravity's OAuth client secret. After an hour without `agy`, the panel therefore shows "Antigravity login expired." and a "Refresh Antigravity login" button.

When you click the button, the app runs `agy models`, which lists the available models. To do that, `agy` renews its own token and saves it where it keeps its login. If the app read the login from a token file, it sets `SSH_TTY`, so that an `agy` older than 1.6 renews the file and not the Keychain. Listing models doesn't use any of your Antigravity quota. The app runs the command with auto-update turned off, with a 60-second time limit, and with `open` and `xdg-open` replaced by stand-ins that fail, so `agy` can't open a browser sign-in.

If the login still doesn't work after that, for example because the refresh token has expired too, the panel tells you to run `agy` in Terminal and log in again.

The app doesn't run `agy` unless you click the button. The [`aiusage` command](#command-line-tool) runs `agy models` on its own.

## Install

You need macOS 15 or later and Swift 6.2 or later, from Xcode or the Command Line Tools. The build uses only `swift build`; there is no Xcode project.

```sh
script/install
```

The script:

1. builds release binaries of the app and the [`aiusage` command](#command-line-tool)
2. assembles `AIUsage.app` (bundle ID `dk.maragu.aiusage`, no Dock icon)
3. signs both with your first "Apple Development" identity, or ad hoc if you have none
4. copies the command to `~/.local/bin/aiusage`
5. copies the app to `/Applications` and launches it, quitting any running copy first

`script/install --build` only builds and signs `.build/AIUsage.app` and `.build/aiusage`. `script/install --cli` builds, signs and installs only the command. `VERSION=1.2.3 script/install` sets the app's version.

Run the tests with `swift test`.

To start the app when you log in, option-click the menu bar item and turn on "Launch at login".

## Command-line tool

`aiusage` prints the limits that the panel shows, for shells and agents:

```
$ aiusage
Claude
  Weekly           83%  resets Fri 18 Dec 21:00 (in 22h 46m)
  Fable            92%  resets Fri 18 Dec 21:00 (in 22h 46m)
Codex
  Weekly           11%  resets Tue 22 Dec 09:20 (in 4d 11h)
Antigravity
  Gemini · 5-hour   2%  resets Fri 18 Dec 02:00 (in 3h 46m)
  Gemini · Weekly  81%  resets Tue 22 Dec 18:29 (in 4d 20h)
```

The output has one section per provider, always in the order Claude, Codex, Antigravity. Each limit has a line with its name, the percentage used, and when it resets, both absolute and relative. A limit without a reset time has only the name and the percentage. The command prints the limits that the panel shows and skips the ones that the panel skips. The output is plain text without colour, with reset times in English and in your time zone. A provider that isn't set up, which the app would hide, has the line `not set up`. A provider that failed has one line that says what went wrong and what to do about it.

To print only some providers, name them: `aiusage claude codex`. The names are `claude`, `codex` and `antigravity`, or `agy` for short. `aiusage -h` or `aiusage --help` prints the usage.

The exit status is:

- `0` when every provider shown worked, not counting providers that you didn't name and that aren't set up or logged in
- `1` when a provider failed, or when a provider that you named isn't set up or logged in
- `2` for an unknown argument, with the usage on standard error

Each run asks each provider once, all at the same time, and keeps nothing for the next run. Unlike the app, the command therefore doesn't wait after a 429; it prints the error and exits with `1`.

When a Codex or Antigravity login has expired, the command lets the tool refresh it, and then asks the provider once more:

- For Codex, it runs only the `codex app-server` refresh, the first step of the app's "Refresh Codex login" button. It never runs `codex login`.
- For Antigravity, it runs `agy models`, as the app's "Refresh Antigravity login" button does.

Neither refresh opens a browser or uses any of your quota. If the login is still expired afterwards, the error line says what to run: `codex login`, or `agy`. Only Claude Code can refresh a Claude token, so for Claude the line says to open Claude Code.

`script/install` installs the command to `~/.local/bin/aiusage` along with the app. To install only the command, run `script/install --cli`.

## Keychain access

The app reads the `Claude Code-credentials` item with `/usr/bin/security find-generic-password -w`, as claudeusage does. Claude Code writes the item with the same `security` tool, so macOS lets that tool read it without a prompt.

The app doesn't use the Keychain API for this. Each time Claude Code refreshes its token, it updates the item, and that update removes the "Always Allow" that macOS stored for any other app. An app that reads the item directly therefore gets a new Keychain prompt after every token refresh.

You don't normally see a Keychain prompt. If macOS does show one, for example to unlock a locked keychain, the app waits 60 seconds for an answer. After that it shows "Reading the Keychain took too long" and tries again later, with a longer wait each time. If you click "Deny", the app shows "Keychain access was denied" and asks again later, with a longer wait each time.

The app reads Antigravity's Keychain item (service `gemini`, account `antigravity-unified` or `antigravity`) with the same `security` command. It waits the same 60 seconds and shows the same messages.

The `aiusage` command reads both items through the same `security` command. Its own code signature therefore doesn't matter, and macOS doesn't prompt for it either.

The panel says the token expired only when its expiry time in the Keychain item has passed, or when the API rejects it with HTTP 401. A Keychain error has its own message.

## Credential safety

The app reads credentials that belong to other tools, so it handles them carefully:

- **Read only.** The app never writes a Keychain item, its access settings, `auth.json` or the Antigravity token file, and it never refreshes a token itself. Claude Code rotates its token, and a Codex refresh token works only once, so a refresh from another app could log those tools out. The app only asks Codex and `agy` to refresh their own logins, and only when you click that provider's button. The `aiusage` command asks them without a click, but only in ways that can't open a browser or use quota.
- **Re-read on every refresh.** The app reads credentials again for each request and keeps them in memory only for that request.
- **Sent only to the provider.** Tokens go only to `api.anthropic.com`, `chatgpt.com`, `daily-cloudcode-pa.googleapis.com` and `aicode.googleapis.com` over HTTPS. The app refuses redirects, so a token can't be sent anywhere else, and it doesn't store cookies or cache responses.
- **No secrets in logs.** The app logs with `os.Logger` under the subsystem `dk.maragu.aiusage`. It records only the provider, the HTTP status and an error category, and never tokens, headers or response bodies. Each refresh logs a `refresh` line and then one `fetch ok` or `fetch failed` line per provider. To read the log:

  ```sh
  /usr/bin/log show --predicate 'subsystem == "dk.maragu.aiusage"' --last 1h
  ```

  Use the full path `/usr/bin/log`, because in zsh `log` is a shell builtin. `swift test` logs under the same subsystem, so add `AND process == "AIUsage"` to the predicate to see only the app.

- **No telemetry and no third-party dependencies.**

## Adding a provider

Write one new type that conforms to `UsageProvider` in `Sources/AIUsageKit/Usage/UsageProvider.swift`, and add it to the provider lists in `Sources/AIUsage/AIUsageApp.swift` and `Sources/AIUsageCLI/AIUsageCommand.swift`. To let the `aiusage` command select it by name, add the name to `Sources/AIUsageCLI/Invocation.swift`. A provider has a name and returns a list of limits, each with a name, the percentage used, and an optional reset date and severity.

The menu bar shows only the providers in `MenuBarUsage.providers`, in `Sources/AIUsageKit/Usage/MenuBarUsage.swift`. To add a number there, add the provider to that list and give its weekly limit the role `overallWeekly`.

## Licence

MIT. See [LICENSE](LICENSE).
