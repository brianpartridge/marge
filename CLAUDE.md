# Marge

Marge is a macOS menu bar app that monitors the status of your GitHub pull requests.
Read `docs/SPEC.md` for the product spec and `README.md` for the user-facing overview.

## Commands

- `make build` builds the debug binary with SwiftPM.
- `make test` runs the `MargeCore` and `Marge` unit tests.
- `make lint` runs swift-format and swiftlint. Run it before every commit.
- `make format` rewrites sources with swift-format.
- `make app` assembles `build/Marge.app` and signs it with the identity in `.codesign-identity`, else ad-hoc.
- `make signing-cert` creates a self-signed identity "Marge Dev" in the login keychain and records it in `.codesign-identity`.
- `make run` builds the debug bundle and launches it. `make install` builds a release bundle into `~/Applications`.
- `Marge --help` lists the command-line flags and the `MARGE_*` test variables.
- `make icon` regenerates `Resources/AppIcon.icns` from `Scripts/make-icon.swift`.
- `make octicons` downloads the pinned Octicons again into `Sources/Marge/Octicons`.
- `swift run Marge --dump` prints one live snapshot. `swift run Marge --snapshot out.png` renders the menu.
- `MARGE_DEBUG=1 MARGE_DELAY=6 MARGE_AUTO_OPEN=1 .build/debug/Marge` logs the panel frame while data arrives late.
- `MARGE_SAMPLE=1 MARGE_DEBUG=1 MARGE_DRY_OPEN=1 MARGE_AUTO_DETACH=1 MARGE_AUTO_CLICK_AT=4:120,308 .build/debug/Marge`
  clicks inside the open list and prints the URL the click would open. `--help` lists the other probes.

## Layout

- `Sources/MargeCore` holds the models, status logic, GitHub client, merge queues, the CI fleet readers
  (`ActionsFleet.swift`, `ActionsFleet+Runners.swift`, `Tart.swift`), the Secure Enclave secret vault
  (`SecretVault.swift`), and the Claude session index. It has no UI imports.
- `Sources/Marge` holds the SwiftUI app: menu bar label, pop-down menu, settings.
- `Tests/MargeCoreTests` holds Swift Testing tests for `MargeCore`. `Tests/MargeTests` holds the
  app-side tests: the model's polling, presentation, and docking rules, and the window fit.
- `Resources/Info.plist` is the bundle manifest used by `make app`. `Resources/AppIcon.icns` is the app icon.
- `Scripts/` holds the icon renderer, the icns builder, and the Octicons fetch script.
- `Sources/Marge/Octicons` holds GitHub's Octicons as SVG files, with their MIT license.

## Conventions

- Swift 6 language mode with strict concurrency. Keep `MargeCore` types `Sendable`.
- Put all GitHub-specific parsing in `MargeCore`. Views only render model state.
- Add a unit test for every status rule. The rules are the product.
- The menu bar window takes the content's ideal height and does not grow for a flexible
  scroll view. Give the list an explicit measured height (see `MenuView`).
- `MenuBarExtra` keeps only the first image and the first text of its label. `MenuBarItem`
  draws the whole label into one image. `--snapshot` does not show the live item. Check it
  with `MARGE_SAMPLE=1 MARGE_MENUBAR_SNAPSHOT=out.png .build/debug/Marge`.
- Use an Octicon for a status glyph when one fits, else an SF Symbol. Name it with `Glyph` in
  `StatusStyle.swift`. To add an Octicon, add it to `Scripts/fetch-octicons.sh` and run `make octicons`.
- Commit as `Brian Partridge <brianpartridge@gmail.com>` (set in the local git config).
