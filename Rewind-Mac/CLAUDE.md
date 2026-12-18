# Rewind-Mac

Native macOS app for Rewind Agent: chat, shell sessions with snapshot undo,
approvals, meetings, and Mac integrations in one window, plus the `rewind`
command line (`RewindCLI`) and an MCP server (`RewindMCPServer`).

## Layout

- `Sources/Rewind` — the app.
- `Sources/RewindAgentCore`, `Sources/RewindShellCore`,
  `Sources/RewindMCPCore`, `Sources/RewindSetupCore` — shared libraries.
- `Sources/RewindCLI` — the `rewind` command line shipped in the app bundle.
- `Tests/RewindTests` — the Swift test suite.
- `scripts/` — contract checks, identity scan, and release helpers.
- `docs/` — capability contract and design documents. `scripts/check-contract.py`
  verifies the docs against the feature registry; run it after editing either.

## Build and test

Requires Apple silicon, macOS 14 or later, and a current Xcode.

```bash
swift build
swift test -c debug
python3 scripts/check-contract.py
./build.sh        # release build, signing, and install
```

Run tests in debug configuration: some test seams exist only under `#if DEBUG`,
so a release test build does not compile.

## Conventions

- Local-first: chat can run entirely on a local model through Ollama; no
  account or server is required.
- Destructive shell commands snapshot the project first so undo can restore it.
- API keys live in the macOS Keychain, never on disk.
- User-facing copy names the product Rewind Agent and the bundled local model
  Rewind Local.
