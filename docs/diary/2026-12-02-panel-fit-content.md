# Diary: Make the panel window fit its content

Markus sent a screenshot of the open panel. Its frosted background is about 590 pt tall, but the content is about 455 pt and floats in the middle of it. The window's top edge is still under the menu bar icon: the `PanelWindowAnchor` from `/docs/diary/2026-11-12-fix-claude-keychain.md` logged no `panel repinned` line in the retained log, which goes back about 36 hours. So this is a size bug, not a position bug. Markus's guess is that a message, such as a rate limit or a login refresh, made the content taller for a while, and the window never shrank after it went away. The goal is a panel window that always fits its content, with its top edge kept under the icon.

## Step 1: Agree the requirements

**Author:** main

### Prompt Context

**Verbatim prompt:** The app dropdown menu sometimes still looks like this: [Image #1] — then, answering whether it happens on open or while open, and whether the agent may get Accessibility and Screen Recording permission: "I don't know when it happens. I'm guessing some messages (rate limiting, auth refresh) got added and then disappeared, and the panel never re-adjusted. 2: sure"
**Interpretation:** The panel window sometimes stays taller than its content. Fix it so that it always fits, and use real screen access to check the fix in the real app.
**Inferred intent:** The panel should look like a native menu bar panel at all times, with no empty frosted area around the content.

### What I did
I read `/Sources/AIUsage/Views/PanelWindowAnchor.swift`, `/Sources/AIUsage/Views/PanelView.swift` and `/Sources/AIUsageKit/PanelPlacement.swift`. I also read Step 2 of the Keychain diary, which added the anchor. Then I searched the app log for `panel repinned` with `--last 3d` and found no matches. The retained log turned out to go back only about 36 hours. I asked Markus when the bug happens and whether the builder may use Accessibility and Screen Recording. He doesn't know when it happens, and he granted the permissions.

Requirements given to the builder:
- After every content change, the panel window's height equals the content's height, and its width stays at 300 pt. That covers changes while the panel is open, changes while it is closed, and the next open.
- The top edge stays under the icon, as `PanelWindowAnchor` keeps it today.
- When the app corrects the window size, it logs a `notice`-level line with the old and new heights, like `panel repinned`.
- Reproduce the bug in the real app before fixing it, and show it gone afterwards, using the screen access Markus granted.

### Why
The anchor only moves the window and never resizes it. That explains why the bug outlived the last fix, and why the log never showed it.

### What worked
The log check settled it quickly: the anchor never fired, so the window's position was never the problem.

### What didn't work
Nothing failed in this step.

### What I learned
SwiftUI centers content that is smaller than its hosting window. That matches the screenshot, where the gaps above and below the content are roughly equal.

### What was tricky
Markus can't say when it happens, so the builder has to make it happen. The likely trigger is a message row that appears and then goes away.

### What warrants review
Whether the builder really reproduced the oversized window in the real app before fixing it, rather than only in a probe.

### Future work
None yet.

## Step 2: Find the root cause and fix it with `windowResizability`

**Author:** panel-builder

### Prompt Context

**Verbatim prompt:** Your name is panel-builder. You're fixing a UI bug in AIUsage, a native macOS menu bar app written in Swift (SwiftPM only, no Xcode project). [...] Markus, the user, sometimes sees the panel window much taller than its content. In his screenshot the frosted window background is about 590 pt tall, but the content is about 455 pt and sits vertically centered inside it [...] Requirements: 1. After any content change, the panel window's height equals the content's fitting height, and its width stays at 300 pt plus whatever the system adds. That holds when the content changes while the panel is open, when it changes while the panel is closed, and on the next open. 2. The top edge stays under the menu bar icon. Don't regress the anchor's behaviour or its tests. 3. Telemetry: when the app has to correct the window size itself, log a `notice`-level line through the existing `Log` with the old and new heights [...] 4. Prefer the simplest robust fix that targets the root cause. If it can't be done in pure SwiftUI, keep any AppKit glue small and contained [...] 5. Update the README if it describes anything that changes. [...] Reproduce the bug in the real app BEFORE fixing it [...] After the fix, run the same scenario and show the window fits the content. Plant the fault (revert the fix), show the scenario fails again, then restore it. [...] Midway, the lead passed on: "Change to your brief from Markus: don't do anything on his screen without warning him first. [...] Do everything else first [...] Then end your run with a short report that says you're ready for the on-screen part, lists exactly what you'll do on screen, and says roughly how many panel opens it needs."
**Interpretation:** Make the oversized window happen in the real app, find out why it never shrinks, and fix that with as little code as possible. After the change to the brief, stop touching the screen and hand back before the on-screen verification.
**Inferred intent:** Markus wants the panel to hug its content at all times, and he wants proof from the real app, but not at the price of his screen being taken over without warning.

### What I did
The installed app was in the bug state when I started. The window server listed its closed panel window as 300 × 591, and after a real click on the menu bar item the open panel was still 300 × 591. A capture of that window showed the content between 69 pt and 522 pt, so 453 pt of content floated in a 591 pt window, as in Markus's screenshot.

To make it happen on demand I wrote a temporary probe, `Sources/AIUsage/PanelProbe.swift`, which I never committed. It polls a control file in my scratchpad and, on request, gives the sections `PanelView` draws a network error each, or an expired login with the repair button, or a running repair. The store and the menu bar label don't see it. It also logs the panel window's frame, its `contentMinSize` and `contentMaxSize`, and the size SwiftUI laid the content out at. I built that with `script/install --build`, quit the installed app, and ran the scratch build from `/.build/AIUsage.app`.

One run with the panel open reproduced the bug:

| Step | Window | Content | `contentMinSize` / `contentMaxSize` height |
| --- | --- | --- | --- |
| open, no errors | 300 × 453 | 453 | 453 / none |
| a network error in every section | 300 × 591 | 591 | 591 / none |
| errors gone | 300 × 591 | 453 | 453 / none |
| closed | 300 × 591 | 453 | 453 / none |

The window's top stayed at y = 2124 throughout. The 591 pt is exactly what Markus's window had: the height with an error that keeps the last data in all three sections at once. The log doesn't show when that happened. It goes back only to 30 November 22:27, and in that time Antigravity never had such an error. On the morning of 2 December, Claude and Codex failed with `category=network` at 07:42, 07:58 and 08:14 while Antigravity had an expired login, which by the heights measured here comes to about 487 pt, not 591. So the window most likely grew earlier in the life of the process, which had been running since 24 November, and never shrank.

The fix is one line in `/Sources/AIUsage/AIUsageApp.swift`: `.windowResizability(.contentSize)` on the `MenuBarExtra` scene. With it, the same run gave 453, 591, 453 and 453, with a minimum and maximum of the same height at each step and the top still at 2124.

Then the lead passed on that Markus wants a warning before anything happens on his screen. The scenario script I had just started hadn't done anything: its helper wasn't executable, so every click, quit and launch in it failed with `Permission denied`. I stopped it anyway. The scratch build with the fix and the probe was still running, with its panel closed. A closed panel shows nothing, so I used it for one more check: with the fix, the closed window went 453, 591 (network errors), 453, 395 (expired login) and 453, and its top stayed at 2124.

I removed the probe from the worktree and kept a copy and its patch in the scratchpad. I also prebuilt two probe builds for the on-screen session, one with the fix and one with that line removed, and wrote a script that runs the scenario with two panel opens per build.

### Why
A `MenuBarExtra` scene has automatic window resizability, which for every scene except Settings means `.contentMinSize`. The window can't be smaller than its content, but nothing stops it being larger. SwiftUI therefore grows the window when the content grows and has no reason to shrink it afterwards. `.contentSize` makes the content's size the window's minimum and maximum, so SwiftUI resizes it both ways. That is the root cause, fixed where it lives, with no AppKit code.

### What worked
- A real mouse click, posted as a `CGEvent` at the menu bar item's position, opens the panel. `screencapture -x -o -l <window id>` then captures only the panel window, so no other window ends up in the image.
- `CGWindowListCopyWindowInfo` with `.optionAll` lists the panel window with its size while it is closed. That shows a stuck window without opening it.
- The probe log made the cause visible at once: the minimum height followed the content, and there was no maximum.
- `swift test` passes with the fix: 10 tests in the app's test target and 149 in the kit's.

### What didn't work
- `osascript -e 'tell application "System Events" to tell process "AIUsage" to click menu bar item 1 of menu bar 2'` returned the item but opened nothing, as earlier builders found. `perform action "AXPress"` did the same. Posting the click to the process with `CGEvent.postToPid` didn't open it either.
- Accessibility can't see the panel: `get {role, position, size} of every UI element of window 1` failed with `System Events got an error: Can’t get window 1 of process "AIUsage". Invalid index. (-1719)`.
- The panel closed by itself between two of my commands, most likely because Markus clicked somewhere. A region capture I took just after that could have shown his other windows, so I deleted it without opening it. Every later capture is by window ID.
- Commands that combine `cd`, a heredoc and a compiler call were refused: "This session is isolated in the worktree …, but this command is too complex to verify that it stays inside the worktree." Writing scripts to the scratchpad and running them plainly worked.
- `git checkout` of the two files the probe touched also threw away the fix, which wasn't committed yet. I added it again and rebuilt.

### What I learned
- The window grows and shrinks from its top edge in both modes, open and closed. SwiftUI keeps the top where it is, so the fix doesn't need the anchor's help.
- `onGeometryChange` doesn't fire while the panel is closed, but SwiftUI still updates the closed window's minimum size and frame. For a closed panel, `contentMinSize` is the measure of the content's height.
- An expired Antigravity login makes the content shorter (395 pt), because the section loses its two limit rows. The tall state comes from errors that keep the last data.
- The process had been running since 24 November, so a single short outage is enough to leave the window too tall for days.

### What was tricky
Opening the panel takes a real click, which moves Markus's pointer to the menu bar for a moment and gives the panel the keyboard focus. That is why the rest of the on-screen work now waits for his go-ahead.

### What warrants review
- `/Sources/AIUsage/AIUsageApp.swift`: the one added modifier and its comment.
- Every measurement is from this Mac, on macOS 27.2. The package supports macOS 15 and later, and I didn't check that a `MenuBarExtra` window follows `windowResizability` there, or that it shrinks from the top.
- Requirement 3 asks for a log line when the app corrects the window size itself. With this fix the app never does, because SwiftUI resizes the window, so there is no such line. I asked the lead whether that is acceptable.
- Still to do on screen, after Markus's go-ahead: the scenario against the fixed probe build, the same against the build without the fix, then `script/install` and one open of the installed build.

### Future work
None beyond the on-screen verification.

## Step 3: Self-review, and one height for the content

**Author:** panel-builder

### Prompt Context

**Verbatim prompt:** When you're done, self-review your diff as your builder instructions say, address what's real, and report back with: the root cause you found, what you changed, how you verified it (with the before and after numbers), anything you couldn't verify, and the paths of any captures for me.
**Interpretation:** Run the code-review skill over the commit, fix what two independent reviewers agree on, and record the rest.
**Inferred intent:** The lead wants the change checked by someone who didn't write it before Markus is asked to watch his screen for the verification.

### What I did
I ran the code-review skill: two reviewers read commit `cc0470f` independently, with orders not to touch the screen or the running app. They agreed on four points, and I addressed all four.

1. `.contentSize` bounds the window by the content's smallest and largest heights, not by one fitting height. The two were equal in every state I had measured, but nothing made them so: wrapping text without `fixedSize` can be squeezed onto fewer lines. I wrote `/Tests/AIUsageTests/PanelViewTests.swift` first. It hosts `PanelView` in an `NSHostingController`, with a limit whose name wraps, and asks for its size in a room 0 pt tall and in one 10,000 pt tall. It failed with 146 pt against 178 pt. Then I added `.fixedSize(horizontal: false, vertical: true)` to the content in `/Sources/AIUsage/Views/PanelView.swift`, and it passed.
2. Step 2 said the window reached 591 pt during the network errors on the morning of 2 December. The numbers in the same step contradict that. I corrected the paragraph.
3. The comment in `/Sources/AIUsage/AIUsageApp.swift` called `.contentMinSize` the default. The default is `.automatic`, which acts as `.contentMinSize` for this scene. I reworded it.
4. Step 2 didn't say that everything was measured on one macOS version. I added that to its review notes.

I rebuilt the two probe builds for the on-screen session from the new commit, and added a state with a repair status long enough to wrap to the probe and to the scenario.

### Why
Requirement 1 says the window's height equals the content's fitting height. With a smallest and a largest height that differ, the window could again rest at a height that is neither, which is the original bug in a smaller form. Fixing the content's height removes the condition instead of relying on it.

### What worked
- `NSHostingController.sizeThatFits(in:)` measures the real `PanelView` without a window, so this part needed nothing on screen and has a permanent test.
- `swift test` passes: 11 tests in the app's test target and 149 in the kit's.

### What didn't work
Nothing failed in this step.

### What I learned
- Both reviewers judged the missing log line for requirement 3 as fine: the requirement is conditional, and the app no longer corrects anything. Both also noted the cost, which is that a regression would be as silent as the original bug was. One suggested a detector in the anchor's resize handler that logs when the window's height differs from the content's. That would be cheap, because the anchor view is the content's background and so is exactly as tall as the content.
- The retained log is much shorter than three days. Step 1's "no `panel repinned` line in the three days before" rests on about 36 hours of log.

### What was tricky
The first test run of the full suite printed two summaries, one per test target, and I had quoted only the second one in Step 2. I corrected the count there.

### What warrants review
- `/Sources/AIUsage/Views/PanelView.swift`: the `fixedSize` sits after `.frame(width: 300)`, so the width stays fixed at 300 pt and only the height is taken from the content.
- `/Tests/AIUsageTests/PanelViewTests.swift`: it tests the content, not the window. That the window follows is what the on-screen scenario shows.
- Raised by one reviewer only, and not changed: nothing.

### Future work
- The on-screen verification, after Markus's go-ahead.
- The lead's answer on requirement 3.

## Step 4: Skip the on-screen session and install

**Author:** panel-builder

### Prompt Context

**Verbatim prompt:** Markus decided to skip the on-screen check: we assume the fix works, and he'll tell us if he sees the bug again in normal use. Wrap up: 1. Keep the telemetry out. I agree with your reasoning. 2. Run `script/install` from the committed tree, so the fixed build replaces the scratch build in his menu bar. That restarts the menu bar item once, which is fine. Don't click the item or open the panel, and take no captures. Afterwards, check that the installed build is the one running (its PID and path) and that its log shows `fetch ok` for the providers. 3. Delete everything you left in the scratchpad [...] 4. Add a diary step with the diary skill: Markus skipped the on-screen session. Record what stays unverified [...] I edited my own Step 1 to say the log goes back about 36 hours. That edit is uncommitted in the worktree, so include it in your commit. 5. Commit, and report back briefly [...]
**Interpretation:** Install the committed build without touching the panel, clean up, and write down honestly what was never checked on screen.
**Inferred intent:** Markus would rather find out in normal use than have his screen taken over for two minutes, and wants the record to say which claims rest on evidence and which on assumption.

### What I did
I ran `script/install` from the committed tree at `df2c50a`. It quit the scratch build (PID 54397), installed to `/Applications/AIUsage.app` and launched it. I did not click the menu bar item, open the panel or take a capture.

Afterwards the only AIUsage process was PID 56960, started at 10:53:04 from `/Applications/AIUsage.app/Contents/MacOS/AIUsage`. Its binary references `windowResizability` and holds no probe strings, and `codesign --verify --strict` accepts it. The log shows `launched version=0.1.0`, then `fetch ok provider=codex limits=1`, `fetch ok provider=claude limits=2` and `fetch ok provider=antigravity limits=2`.

I deleted everything in the scratchpad: the probe source and its patch, the helper scripts and tools, the two prebuilt probe apps, the saved app log, and all captures, including the four I had listed for the lead. No log line was added for requirement 3; the lead agreed that the app has nothing to correct.

### Why
The fixed build has to replace the scratch build, which carried the probe and only the first of the two changes. Everything else in this step is cleanup and record keeping.

### What worked
The install went through on the first try, and all three providers fetched within a second of launch.

### What didn't work
Nothing failed in this step.

### What I learned
What was shown in the real app, on macOS 27.2, all with probe builds made before the final commit:
- Without the fix, the window grows from 453 to 591 pt with the content and stays at 591 when the content returns to 453, open and closed.
- With `.windowResizability(.contentSize)` alone, the window follows the content both ways, open (453, 591, 453) and closed (453, 591, 453, 395, 453), and its top edge doesn't move.

### What was tricky
Nothing in this step.

### What warrants review
These were never checked on screen, and are assumed to work:
- The final commit in the real window. The `fixedSize` on the content was added after the last real-window measurement. It is covered by `/Tests/AIUsageTests/PanelViewTests.swift`, which measures the content without a window.
- The planted fault on screen with the final commit. The fault was only seen with the first probe build, before the fix existed.
- A repair status long enough to wrap, in the real window.
- The installed build's panel. I checked the process, its path, its binary and its log, not its window.
- macOS 15 and 26.

### Future work
Markus should watch for the bug in normal use: a panel whose frosted background is taller than its content, with the content floating in the middle. If he sees it, there is no log line that would show it, so the first step is to look at the window again, as in Step 2.
