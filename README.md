# Rewind Agent 3.5.0

[![Build](https://github.com/durgaprasad-mr/rewind-agent/actions/workflows/build-rewind.yml/badge.svg?branch=main)](https://github.com/durgaprasad-mr/rewind-agent/actions/workflows/build-rewind.yml)
[![Version 3.5.0](https://img.shields.io/badge/version-3.5.0-586B98)](README.md)
[![macOS 14+ Apple silicon](https://img.shields.io/badge/macOS-14%2B%20Apple%20silicon-303E60)](#build-the-native-mac-app)
[![MIT license](https://img.shields.io/badge/license-MIT-42705B)](LICENSE)
[![Grux Local](https://img.shields.io/badge/model-Grux%20Local-7D64AC)](https://github.com/dotcomjack/grux-local)
[![Live proof](https://img.shields.io/badge/demo-live%20proof-426F9E)](docs/rewind-verification.md)

Rewind Agent is an independent MIT-licensed update built from [Grux v3.4.0](https://github.com/dotcomjack/grux/releases/tag/v3.4.0), pinned at commit `d0fbafeb7023939836190eb4d7d6e00a3e14c08d`. It carries forward the native macOS agent, local model support, command approvals, file snapshots, voice and meeting tools, and the Grux CLI. The original [Grux documentation](GRUX-UPSTREAM.md) describes the upstream capabilities. The upstream workspace-specific assistant settings are omitted. The original CI definition is retained for reference, and this fork uses its own hosted build workflow.

## Live demo and screenshots

[![Animated walkthrough of Rewind Agent receiving a local reply and saving a snapshot](docs/media/rewind-agent-live.gif)](Companion/static/media/workbench-walkthrough.mp4)

The live recording shows the browser companion using Grux Local 2B through Ollama, then approving a sample edit and opening its snapshot. [Watch the full MP4](Companion/static/media/workbench-walkthrough.mp4) · [Read the verification notes](docs/rewind-verification.md)

### Dashboard

![Rewind Agent dashboard with a dark navigation rail, pastel activity cards, and a side-by-side review queue and diff](Companion/static/media/review-queue.png)

### Local chat and edit review

| Grux Local 2B reply | Model-proposed edit awaiting approval |
| --- | --- |
| [![The local agent summarizes selected launch notes](Companion/static/media/local-agent.png)](Companion/static/media/local-agent.png) | [![Line-by-line preview of the model's proposed checklist edit](docs/rewind-proof/grux-local-edit-review.png)](docs/rewind-proof/grux-local-edit-review.png) |

## What changed

- **Media Studio** opens from the native Command Panel, the menu-bar menu, or **Studio → Open Media Studio**. It launches the bundled Python companion on loopback and opens the local workspace in your browser.
- **Image and video jobs** use local ComfyUI. Media Studio queues text-to-image PNGs and short Wan MP4s, reports status while jobs render, and provides previews and downloads.
- **Local chat and edit review** are available in the companion alongside the native agent. The companion uses Ollama for chat and has its own workspace, review queue and snapshots.
- **Release checks** point to this project’s GitHub releases. The native bundle retains Grux’s application identifier, data paths, and protocol names for upgrade compatibility. Quit Grux before opening Rewind Agent if you already have Grux installed.

## Build the native Mac app

Requires Apple silicon macOS, Xcode with Swift 6 or newer, and Python 3.10 or newer.

```sh
./scripts/build-macos.sh
```

The script creates `dist/rewind-agent-macos-arm64.zip` with the native app, CLI, and companion. The default app is ad-hoc signed. Set `REWIND_SIGN_ID` to use your own signing identity. Distribution to other Macs requires separate Developer ID signing and notarization. The build leaves the current installation alone.

GitHub Actions tests the Python companion and then builds the native app on a macOS runner. Download the resulting ZIP from the **Build Rewind Agent** workflow artifacts.

## Models and setup

The native agent retains the [Grux Local](https://github.com/dotcomjack/grux-local) setup. On an Apple silicon Mac with Ollama 0.40.8 or later, choose the 2B, 4B, or 9B model in first-run setup, or pull the text-only 2B manually:

```sh
ollama pull gruxai.com/grux/grux-local:2b
```

The upstream model card recommends the 2B for 8 GB Macs, the 4B for 16 GB and up, and the 9B for 24 GB and up. In the companion, refresh **Ollama model** to choose any installed tag. For Media Studio, start [ComfyUI](https://docs.comfy.org/installation/desktop/macos) on port 8188 and install an image checkpoint or the listed Wan video models. For the companion’s local chat, start [Ollama](https://ollama.com/download/mac) and install a local model. See the [companion setup guide](Companion/README.md) for details and alternate ports.

## License

Grux’s MIT notice and dependency notices are included in [LICENSE](LICENSE) and [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). The Python companion has its own [MIT license](Companion/LICENSE).
