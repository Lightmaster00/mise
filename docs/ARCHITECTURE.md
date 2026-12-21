# How Mise is built

Mise is one Swift package (`Package.swift`): an executable target in `Sources/Mise`
and its tests in `Tests/MiseTests`. `build.sh` turns the executable into a signed
`Mise.app` with `Resources/Info.plist`.

## Source files

| File | Lines | Role |
|------|------:|------|
| `App.swift` | 80 | Entry point. |
| `ContentView.swift` | 522 | Main window and canvas. |
| `Devices.swift` | 759 | Devices drawn in vector (phone, tablet, laptop, display, watch, browser) and print items. |
| `Export.swift` | 249 | Export to PNG, JPEG or HEIC at 1x–4x, batch export. |
| `InspectorView.swift` | 657 | Inspector. |
| `Localization.swift` | 237 | Interface strings in English, French, Spanish, German and Japanese, picked from the system language. |
| `Model.swift` | 226 | Project: canvas, devices, background. |
| `Renderer.swift` | 533 | Draws a project with perspective, shadow and reflection. |
| `Store.swift` | 313 | `.mise` files and recent projects. |
| `Templates.swift` | 176 | Ready-made templates. |
| `Updater.swift` | 311 | In-app updates: reads the latest GitHub release, downloads the `.zip`, checks that the new app satisfies the running app's code-signing requirement, then swaps it in and relaunches. |

## Tests

`swift test` runs `MiseTests.swift`. They cover the logic that runs without the
interface; screens are checked by hand.

## Continuous integration

- `.github/workflows/ci.yml`: on every push and pull request, builds the app and runs the tests on a Mac.
- `.github/workflows/release.yml`: on a push to `main` whose `CFBundleShortVersionString` has no
  release yet, tests, builds, signs and publishes `Mise.dmg` (downloads) and `Mise.zip`
  (in-app updates). Without the signing secrets it stops with a notice.

## Updates

`Updater.swift` reads the latest release of this repository, downloads the `.zip`, checks with
`codesign` that the new app satisfies the running app's designated requirement (same certificate),
then replaces the app and relaunches it.
