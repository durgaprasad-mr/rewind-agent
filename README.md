# Rewind Agent 3.5.0

[![Build](https://github.com/durgaprasad-mr/rewind-agent/actions/workflows/build-rewind.yml/badge.svg?branch=main)](https://github.com/durgaprasad-mr/rewind-agent/actions/workflows/build-rewind.yml)
[![Version 3.5.0](https://img.shields.io/badge/version-3.5.0-586B98)](#whats-new-in-350)
[![macOS 14+ Apple silicon](https://img.shields.io/badge/macOS-14%2B%20Apple%20silicon-303E60)](#install)
[![MIT license](https://img.shields.io/badge/license-MIT-42705B)](LICENSE)
[![Local models](https://img.shields.io/badge/models-local-7D64AC)](#local-models-and-media-setup)
[![Live demo](https://img.shields.io/badge/demo-live-426F9E)](#live-demo-and-screenshots)

Rewind Agent is a local AI agent for Apple silicon Macs. Chat with a model on your Mac, review proposed shell commands and workspace edits, and restore earlier file versions. Version 3.5.0 adds a Media Studio for rendering images and short videos from prompts.

## What's new in 3.5.0

- **Media Studio.** Open it from the Command Panel, menu bar, or **Studio → Open Media Studio**. The app starts its bundled Python companion locally and opens it in your browser.
- **Image and video generation.** Choose a prompt, aspect ratio, and optional seed. Local ComfyUI renders PNGs and short MP4s with job status, previews, and downloads.
- **File-aware chat.** Select workspace files for context, ask a local model about them, and send proposed changes to the review queue. Approving an edit creates a restorable snapshot.
- **Native macOS tools.** Use the Command Panel and CLI for shell approvals, voice input, meeting tools, and the existing macOS integrations. [Native tool reference](GRUX-UPSTREAM.md)

## Live demo and screenshots

[![Live walkthrough of a local reply, review queue, and saved snapshot](docs/media/rewind-agent-live.gif)](Companion/static/media/workbench-walkthrough.mp4)

The recording shows the browser companion receiving a real Grux Local 2B reply through Ollama, approving a sample edit, and opening its snapshot. [Watch the full MP4](Companion/static/media/workbench-walkthrough.mp4) · [See the test evidence](docs/rewind-verification.md)

### Dashboard

![Rewind Agent dashboard with workspace activity, status cards, review queue, and diff preview](Companion/static/media/review-queue.png)

### Local chat and edit review

| Local model reply | Proposed edit awaiting approval |
| --- | --- |
| [![The local agent summarizes selected launch notes](Companion/static/media/local-agent.png)](Companion/static/media/local-agent.png) | [![Line-by-line preview of a model-proposed edit](docs/rewind-proof/grux-local-edit-review.png)](docs/rewind-proof/grux-local-edit-review.png) |

## Install

Requires macOS 14 or newer on Apple silicon. In **Build Rewind Agent**, open a successful run and download **rewind-native-macos-arm64** from **Artifacts**. The package contains the app, CLI, and companion. GitHub's build is ad-hoc signed. [GitHub Actions builds](https://github.com/durgaprasad-mr/rewind-agent/actions/workflows/build-rewind.yml)

If you already use Grux, quit it before opening Rewind Agent. The apps share the application identifier and data paths for upgrade compatibility.

## Local models and media setup

Open first-run setup and choose a local model. Grux Local requires Ollama 0.40.8 or newer. To install the text-only 2B model manually, run:

```sh
ollama pull gruxai.com/grux/grux-local:2b
```

The model documentation recommends 2B for 8 GB Macs, 4B for 16 GB and up, and 9B for 24 GB and up. In the companion, use **Refresh models** to find your installed model. [Ollama for macOS](https://ollama.com/download/mac) · [Supported model tags and requirements](https://github.com/dotcomjack/grux-local)

Start ComfyUI on port 8188 and install a compatible image checkpoint or the Wan text-to-video models. The companion guide lists model files and how to use a different port. [ComfyUI setup](https://docs.comfy.org/installation/desktop/macos) · [Media Studio setup](Companion/README.md#generate-images-and-videos-locally)

## Build the native Mac app

On an Apple silicon Mac with Xcode, Swift 6 or newer, and Python 3.10 or newer, run:

```sh
./scripts/build-macos.sh
```

The build writes `dist/rewind-agent-macos-arm64.zip`. Set `REWIND_SIGN_ID` to use your own signing identity. Distribution to other Macs requires Developer ID signing and notarization.

## License

Rewind Agent is MIT licensed. [License](LICENSE) · [Dependency notices](THIRD-PARTY-NOTICES.md) · [Companion license](Companion/LICENSE)
