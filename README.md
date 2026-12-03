# Marge

Marge is a macOS menu bar app that watches your GitHub pull requests and tells you
when one needs you. It is built for a workflow where an agent opens a pull request,
watches CI, and answers review feedback, and you only look at the code once every
other gate has passed.

**Status: alpha.** The product spec is in [docs/SPEC.md](docs/SPEC.md). The app
reads live data from GitHub through the `gh` CLI token.

## What it shows

Each open pull request gets one row in the pop-down menu with:

| Column | States |
| --- | --- |
| Copilot review | none, requested, in progress, 🔴, 🟡 changes recommended, 🔵 needs a closer look, 🟢 approval recommended |
| Reviewer approval | none, review required, changes requested, approved |
| CI | none, queued, in progress, failed, passed |
| Stack | none, official (`gh stack` or Graphite footer), unofficial (inferred from base branches). Green when every member is ready and not a draft. Rows above an unready member are grayed out. |
| Branch | the head branch under the title, with a copy button |
| Claude session | a line with the session title and an arrow that opens it in the Claude app |
| Tickets | keys such as `ENG-1707` and issue numbers such as `#42` from the title, one line each, with a copy button and an arrow |
| Merge status | one of: numbered list in the merge queue, bolt for auto-merge, grey pencil for a draft, green document-and-magnifier when ready for review |
| Phase | working, waiting for review, blocked, needs your review, ready to merge, merging |

The list has three sections:

- **Merge queues.** Above the sections, every merge queue of your repositories with
  everyone's entries: position, state, who, time in the queue, and GitHub's merge
  estimate. Your own entries stand out.
- **Merging.** In the merge queue, or auto-merge is on. GitHub merges it when its gates pass.
- **Ready for you.** Copilot, CI, and merge checks pass, and any reviewer has approved.
- **Waiting for others.** The same gates pass, but a reviewer has not approved yet.
- **WIP.** Copilot, CI, or the agent are still iterating. Drafts sit here.

Drag an edge of the pop-down or the panel to resize it. The width sticks, and the
height sets how tall the list may grow before it scrolls.

Drag the pop-down away from the menu bar to detach it into a floating panel, or use
the window button in the footer. The panel stays above other windows,
follows you across Spaces, moves by dragging, and remembers its position. It looks
the same as the pop-down. Drag it back until its top touches the menu bar and it
slides into place and reattaches, or use its footer button, or click the menu bar
item. There is only ever one list window.

When a Claude desktop session worked on a pull request, its row gets a third line
with the session title and an arrow. Click it to open the session in the Claude
app. When several sessions match, the line shows "+N" and the context menu lists
them all. Marge reads the app's session files under
`~/Library/Application Support/Claude/claude-code-sessions/`, so this works only on
the Mac where the sessions ran.

The menu bar item rolls this up: the Marge glyph, then a glyph and count for each
section that has pull requests. With nothing open, only the Marge glyph shows.

## Self-review

Marge computes a **needs your review** phase for an agent-authored pull request
when every other gate passes: required checks are green, Copilot has rendered a
verdict and every comment from it is resolved, every thread is resolved, nobody has requested changes,
and the branch has no conflicts. Each gate is configurable in Settings. When you mark
a pull request as self-reviewed, Marge remembers the head commit in
`~/Library/Application Support/Marge/reviewed-heads.json`. A new push clears the mark.

## Notifications

Marge posts a macOS notification when a pull request becomes ready for you, when a
whole stack becomes ready, when someone else merges or closes a pull request, and
when auto-merge stops. It also posts when a CI fleet runner stays down for 5 minutes or
Tartelet stops running, and again when the fleet is whole. A toggle per event lives in
Settings, along with a test button. Clicking a notification opens the pull request, or
the repository's Actions page for a fleet notification. Notifications need the bundled app from
`make run`; the bare `swift run` binary has no bundle identifier and cannot post them.
Notification Center remembers an app's icon from its first registration, so an app
that first asked for permission without an icon keeps showing none. Marge's bundle
identifier is `com.brianpartridge.MargeApp` for that reason.

## Requirements

- macOS 15 or later.
- Xcode 26 or a Swift 6 toolchain.
- The GitHub CLI, logged in: `brew install gh && gh auth login`. Marge reads the
  token with `gh auth token`. The token needs the `repo` scope.
- `swiftlint` for linting (`brew install swiftlint`). `swift-format` ships with Xcode.

## Build and run

```bash
make run
```

This builds the debug binary with SwiftPM, assembles `build/Marge.app` with
`Resources/Info.plist`, ad-hoc signs it, and opens it. The app has no Dock icon.
Look for the merge glyph in the menu bar.

Other targets:

```bash
make build     # swift build
make test      # swift test
make lint      # swift-format lint + swiftlint
make format    # swift-format --in-place
make release   # optimized build
make app       # assemble build/Marge.app without launching
make install   # build a release bundle and copy it to ~/Applications/Marge.app
make signing-cert  # create a self-signed identity, so every build keeps one signature
make icon      # regenerate Resources/AppIcon.icns from Scripts/make-icon.swift
make octicons  # download the pinned Octicons again into Sources/Marge/Octicons
```

A new launch of the bundled app quits any older instance, so a rebuild never leaves
two menu bar items. `make install` gives the app a stable path, which the login item
and the Dock need.
Every `make app` stamps the version from the Makefile and the build number from the
git commit count into the bundle. After an install, launch it with
`open ~/Applications/Marge.app`, and turn the login item off and on again if it was
pointing at the old path.

The app icon is drawn by `Scripts/make-icon.swift`: horizontal layers in Marge's
colors, a scalloped blue hairdo over yellow skin, a row of red necklace beads,
yellow again, and a green dress. It is an original drawing, not artwork from the
show. `make icon` rebuilds the `.icns`, and `make app` copies it into the bundle so
notifications and Finder show it. The script also holds the other candidates;
`ICON_STYLE=<name> make icon` switches, and the `sheet` modes render them together.

The status glyphs are GitHub's [Octicons](https://github.com/primer/octicons), so a
state looks the same in Marge and on github.com. SF Symbols fill the gaps where no
Octicon fits. The SVG files are checked in under `Sources/Marge/Octicons`. To add
one, add its name to `Scripts/fetch-octicons.sh` and run `make octicons`.

You can also open `Package.swift` in Xcode and run the `Marge` scheme.

## Debug

`Marge --help` lists every flag and variable. The main ones:

```bash
swift run Marge --dump                 # one live snapshot as text, plus a feed poll
swift run Marge --snapshot menu.png    # render the menu with sample data
MARGE_SAMPLE=1 swift run Marge         # run the UI on sample data
```

Environment variables: `MARGE_DEBUG=1` prints window geometry and other diagnostics.
`MARGE_DELAY=<seconds>` delays sample data. `MARGE_AUTO_OPEN=1`,
`MARGE_AUTO_DETACH=1`, `MARGE_AUTO_DOCK=<seconds>`, and `MARGE_AUTO_SETTINGS=1`
drive the menu, the panel, and Settings after launch. `MARGE_PRESENCE=<mode>`
overrides the presence setting for one run. `MARGE_TEST_NOTIFICATION=1` posts a
sample notification from the bundled app. `MARGE_PANEL_SNAPSHOT=FILE` and
`MARGE_SETTINGS_SNAPSHOT=FILE` capture the live windows. For `--snapshot`,
`MARGE_DETACHED=1`, `MARGE_EMPTY=1`, `MARGE_SETTINGS=1`, and `MARGE_TOOLTIP=<prefix>`
pick what to render.

## Configuration

Open **Settings…** from the menu. Settings has four panes: General, GitHub, Review
Gates, and Notifications.

- **Start at login.** Registers Marge as a login item. It needs the bundled app
  from `make run`, and macOS may ask you to approve it under Login Items.
- **Show Marge in.** Menu bar, Dock, or both. In Dock mode the floating window is
  the app, and clicking the Dock icon shows it.
- **Polling intervals.** Two pickers from 5 seconds to 15 minutes: one for while
  the list is on screen, default 10 seconds, and one for while it is hidden,
  default 60 seconds. Showing the pop-down or the floating panel refreshes at
  once. After 5 minutes without keyboard or mouse input the hidden interval
  applies, and the first input after that brings a refresh within 5 seconds.
  Marge uses a one-point list query every interval and fetches details only
  for pull requests that changed, so a 60 second interval costs about one
  rate-limit point per minute.
  The refresh glyph's tooltip shows the last refresh time and the remaining
  budget. Under 500 points Marge slows to five minutes and the glyph turns orange.
  Under 100 it waits for the reset and the glyph turns red. Polling pauses while
  the screen is locked and refreshes on unlock.
- **Early refresh.** Marge also polls GitHub's notifications feed every 60 seconds.
  An unchanged reply costs no API budget. When the feed reports activity on a pull
  request, Marge refreshes right away instead of waiting for the next poll. CI
  completion shows up here only if Actions notifications are on in your GitHub
  settings.
- **CI fleet.** The footer shows your self-hosted runners, Tart VMs that Tartelet
  manages on this Mac or on other hosts: how many run a job, and how many jobs
  wait. Click it to open a block under the pull requests with each runner's job and
  progress, and the jobs in line for a runner with the time until one frees up.
  When a runner stays down for 5 minutes, the menu bar shows a red `1/2` server
  glyph and the footer shows how long the runner is down.
  The estimates come from the run times of recent successful jobs. Jobs come from
  the Actions API of your pull request repositories, filtered by the runner label.
  Runners come from GitHub's runner list. The organization's list needs read
  access to its self-hosted runners: create a fine-grained personal access token
  for the organization with the "Self-hosted runners" permission set to read-only,
  and paste it into Settings. Marge uses it for the runner list only. It seals the
  token with a key in the Secure Enclave and keeps only the sealed form, in its
  Application Support folder. Touch ID, or your login password, unlocks it once per
  launch. Settings shows that a token is saved and lets you remove it.
  Without it, Marge tries your `gh` token, which needs `admin:org` from an org
  admin, then each repository's list, which needs repo admin. VMs on this Mac
  come from `tart list`, so a stopped VM shows even without a runner list.
- **GitHub.** The search query (default `is:pr is:open author:@me archived:false`),
  an optional path to `gh`, and the agent commit email marker (default `+claude`).
  Each field applies one second after you stop typing, or when you press Return.
- **Self-review gates.** Toggle which conditions must pass before a pull request
  counts as needing your review, and whether only agent-authored pull requests
  enter that flow.

## Project layout

```
Sources/MargeCore         Models, status rules, stack detection (no UI)
Sources/MargeCore/GitHub  Token provider, HTTP layer, GraphQL queries, Copilot parser, assembler
Sources/Marge             SwiftUI app: menu bar label, pop-down menu, settings, --dump
Tests/MargeCoreTests      Swift Testing suites with fixtures captured from real replies
Resources/Info.plist      Bundle manifest for make app
docs/SPEC.md              Product spec, decisions, and open questions
```

## Roadmap

1. Favorite repositories as an opt-in filter.
2. Row actions that write to GitHub, such as marking a draft ready.

## License

MIT. See [LICENSE](LICENSE).

The Octicons in `Sources/Marge/Octicons` are © GitHub, Inc. and MIT licensed. See
[Sources/Marge/Octicons/LICENSE](Sources/Marge/Octicons/LICENSE).
