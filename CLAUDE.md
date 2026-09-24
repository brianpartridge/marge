# Marge

Marge is a macOS menu bar app that monitors the status of your GitHub pull requests.
Read `docs/SPEC.md` for the product spec and `README.md` for the user-facing overview.

## Commands

- `make build` builds the debug binary with SwiftPM.
- `make test` runs the `MargeCore` unit tests.
- `make lint` runs swift-format and swiftlint. Run it before every commit.
- `make format` rewrites sources with swift-format.
- `make app` assembles `build/Marge.app` and ad-hoc signs it.
- `make run` builds the bundle and launches it.

## Layout

- `Sources/MargeCore` holds the models, status logic, and GitHub client. It has no UI imports.
- `Sources/Marge` holds the SwiftUI app: menu bar label, pop-down menu, settings.
- `Tests/MargeCoreTests` holds Swift Testing tests for `MargeCore`.
- `Resources/Info.plist` is the bundle manifest used by `make app`.

## Conventions

- Swift 6 language mode with strict concurrency. Keep `MargeCore` types `Sendable`.
- Put all GitHub-specific parsing in `MargeCore`. Views only render model state.
- Add a unit test for every status rule. The rules are the product.
- Commit as `Brian Partridge <brianpartridge@gmail.com>` (set in the local git config).
