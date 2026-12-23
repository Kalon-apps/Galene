# Contributing

## Build

You need an Apple Silicon Mac with macOS 26 and the Command Line Tools with Swift 6.3 (`xcode-select --install`). Xcode works too.

```bash
swift build
```

`make doctor` checks the tools. `make dev-install` builds a separate **OmniWM Dev** app with its own settings, and `make use-release` switches back to the normal app.

## Test

```bash
make test                                        # everything
Scripts/run-tests.sh SettingsStoreTests          # one class
Scripts/run-tests.sh --jobs 2 ClassA ClassB/testOne
make test-dev-tools                              # the scripts of this repository
```

XCTest comes with Xcode only. Without it, `Scripts/run-tests.sh` uses the small stand-in in `Tests/XCTestStandIn`. It runs every test in a sandbox that cannot reach the screen, the running OmniWM, its settings, the clipboard or the network. Tests that need a real screen fail there; run them with Xcode and `swift test`.

## Rules for a change

- One problem per change, with a test that fails without it.
- Clear names and structure instead of comments; no doc comments.
- No warnings: they are errors in every target.
- `make format-check` and `make lint` need the tools from `flake.nix` (`make setup`).
- After a change to the IPC models, run `python3 Scripts/generate_ipc_wire.py`. The shape of the existing answers must not change, because other programs read them.
- Keep the license header of every file and start new files with the same one.
