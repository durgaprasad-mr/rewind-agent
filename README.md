# Rewind Agent 3.5.0

**Rewind Agent is an open-source AI workspace for macOS with local LLM chat, reviewable file edits, snapshot restoration, and image/video generation through ComfyUI.**

[![Build](https://github.com/durgaprasad-mr/rewind-agent/actions/workflows/build-rewind.yml/badge.svg?branch=main)](https://github.com/durgaprasad-mr/rewind-agent/actions/workflows/build-rewind.yml)
[![Version 3.5.0](https://img.shields.io/badge/version-3.5.0-586B98)](#whats-new-in-350)
[![macOS 14+ Apple silicon](https://img.shields.io/badge/macOS-14%2B%20Apple%20silicon-303E60)](#requirements)
[![Swift](https://img.shields.io/badge/native-Swift-F05138)](Rewind-Mac/Package.swift)
[![Python 3.10+](https://img.shields.io/badge/studio-Python%203.10%2B-3776AB)](Companion/README.md)
[![MIT license](https://img.shields.io/badge/license-MIT-42705B)](LICENSE)
[![Local models](https://img.shields.io/badge/models-Ollama-7D64AC)](#local-models-and-media-setup)
[![Live demo](https://img.shields.io/badge/demo-watch-426F9E)](#live-demo-and-screenshots)

Ask about your work, inspect the actions an agent proposes, and keep a way back when files change. The native app brings chat, shell sessions, approvals, meetings, and Mac integrations into a Command Panel. The bundled browser companion adds a light workspace for file review, snapshots, and local image and video generation.

Use Ollama for local chat, or configure a supported model provider in the native app. Media Studio connects to ComfyUI running on your machine. You choose the model, the services, and which capabilities to enable.

Rewind Agent is an independent, open-source product. It runs on your machine, with your models and your credentials; there is no Rewind account or hosted service behind it.

**[Get a Mac build](https://github.com/durgaprasad-mr/rewind-agent/actions/workflows/build-rewind.yml) · [Build from source](#build-from-source) · [Watch the video](Companion/static/media/workbench-walkthrough.mp4)**

## Live demo and screenshots

[![Rewind Agent live walkthrough: local chat, review queue, and snapshots](docs/media/rewind-agent-live.gif)](Companion/static/media/workbench-walkthrough.mp4)

This recording shows the browser companion receiving a real local-model response through Ollama, approving a sample edit, and opening the saved snapshot. Click the animation for the full MP4.

### A workspace built around review

![Light dashboard with activity, summary cards, pending edits, and a diff preview](Companion/static/media/review-queue.png)

The dashboard brings workspace activity, pending changes, and file differences together. Open a proposal to inspect the unified diff before applying or rejecting it.

### Local chat and model-proposed changes

Ask questions using selected workspace files as context.

[![A real local model reply about selected launch notes](Companion/static/media/local-agent.png)](Companion/static/media/local-agent.png)

### Inspect changes before applying them

Review the proposed edit and approve it when you are ready.

[![A model-proposed checklist edit awaiting approval](docs/rewind-proof/rewind-local-edit-review.png)](docs/rewind-proof/rewind-local-edit-review.png)

### Keep a way back

![Saved snapshot after approving a model-proposed edit](docs/rewind-proof/rewind-local-edit-snapshot.png)

An approved change preserves the prior version. Stage a restore from Snapshots, inspect it, and approve it through the same queue.

Recorded in Rewind’s browser workspace on Linux with Ollama 0.40.22. The video walks through local chat and approval of a sample edit. The separate screenshots show a model-proposed edit and its snapshot. Native Mac interaction and generated image/video output are not shown in this walkthrough.

## Contents

- [What's new in 3.5.0](#whats-new-in-350)
- [What you can do](#what-you-can-do)
- [Requirements](#requirements)
- [Install](#install)
- [First run](#first-run)
- [Local models and media setup](#local-models-and-media-setup)
- [Review, approve, and restore](#review-approve-and-restore)
- [The command line](#the-command-line)
- [Architecture and data storage](#architecture-and-data-storage)
- [Permissions and privacy](#permissions-and-privacy)
- [Build from source](#build-from-source)
- [Tests and verification](#tests-and-verification)
- [Troubleshooting](#troubleshooting)
- [Questions](#questions)
- [Repository layout](#repository-layout)
- [License](#license)

## What's new in 3.5.0

This version extends the native Mac app with a bundled Python companion and a light dashboard for review and media work.

| Addition | How you use it |
| --- | --- |
| Integrated Media Studio launcher | Open it from the Command Panel, menu bar, or **Studio → Open Media Studio**. The native app starts the companion and opens its local address in your browser. |
| File-aware local chat | Choose an installed Ollama model and up to eight workspace files, then ask a question or request a proposed edit. |
| Review queue | Inspect additions, edits, and removals as unified diffs; approve or reject each proposal. |
| Snapshots and restore | Preserve previous content when applying a change and stage a restore when needed. |
| Image and short-video generation | Submit prompts to local ComfyUI, follow job status, preview results, and download PNGs or MP4s. |
| Workspace history and export | Inspect activity over 7 or 30 days, export approved files as a ZIP, and download the audit log as JSON. |

The native Swift application and the Python companion have separate workspaces and storage. Opening Media Studio does not automatically import your native project files.

## What you can do

### Work from the native Command Panel

The native app retains the existing Mac tool surfaces. Each feature shows its setup needs, and experimental surfaces retain their Labs/BETA labels.

| Capability | What it is for | Setup to expect |
| --- | --- | --- |
| Chat and local models | Talk to a model and use the app's tools | Ollama, an Anthropic key, or a configured OpenAI-compatible endpoint |
| Shell and approvals | Run project commands, inspect requests, and use shell snapshots | Project access and the applicable approval gates |
| Mail, calendar, contacts, notes, and documents | Work with connected accounts and Mac data | Account setup and relevant macOS permissions |
| Meetings and voice | Capture meetings and transcribe with on-device WhisperKit | Microphone and system audio permissions for meetings |
| Projects, tasks, schedules, skills, and commands | Organize work and reusable actions | Configure the features you want to use |
| Research | Search the web from the app | Your own search key and network access |
| Focus log and Compare | Use the existing model-assisted workflows | An Anthropic API key |
| Agents and Self-Upgrade | Run the existing developer and automation workflows | The Claude Code CLI with your own sign-in; experimental features have additional caveats |

Local chat does not make every integration offline. Mail still connects to your mail service, web research still uses the network, and some native features require a specific provider.

### Use the browser workspace

Start with a small text file: import it in **Files**, approve the import, select it in **Local agent**, and ask for a summary. The **Files** view also searches file names and contents across the workspace. To make a change, choose **Propose edits**, then inspect the result in **Review queue**. The model's proposal stays pending until you approve it.

For example, select a launch checklist and ask: “Add a step to verify the backup before release. Keep the existing items.” After approval, open **Snapshots** to see the earlier version. Export the workspace ZIP when you want to use the changed files outside the companion.

### Create media locally

In **Media Studio**, choose an image or video workflow, enter a prompt, set an aspect ratio and optional seed, and submit the job (or press Ctrl/Cmd+Enter). ComfyUI performs the rendering; Rewind shows job status and the resulting media. Your unfinished draft is kept while you move between views, a queued render can be cancelled from its card, and video readiness checks every node the workflow needs before submission.

An example prompt for the light visual style is: “A white desktop workspace, soft daylight, pale blue accents, minimal composition, no lettering.” Generation speed depends on your hardware and model. Status updates are live; image and video rendering is not guaranteed to be instantaneous.

## Requirements

| Component | Requirements |
| --- | --- |
| Native app | Apple silicon Mac, macOS 14 or newer |
| Local chat | Current Ollama running locally and an installed model |
| Browser companion / Media Studio | Python 3.10 or newer and a browser; Python is required even when launched from the native app |
| Image generation | Local ComfyUI and an SD 1.5 or SDXL-compatible checkpoint |
| Short-video generation | Local ComfyUI, the Wan 2.1 model files below, and sufficient memory for the workflow |
| Building the Mac app | Apple silicon, Xcode 16 or newer with Swift 6+, and Python 3.10+ |

The current native build targets arm64. Model files are downloaded separately and are not included in the app archive.

## Install

1. Open [Build Rewind Agent](https://github.com/durgaprasad-mr/rewind-agent/actions/workflows/build-rewind.yml) and select a successful run.
2. Under **Artifacts**, download **rewind-native-macos-arm64**. GitHub may require you to sign in to download artifacts.
3. Extract the artifact and the packaged app ZIP inside it, then move **Rewind Agent.app** to Applications.
4. Open the app and follow first-run setup. Install Python 3.10+ before opening Media Studio.

CI builds are ad-hoc signed, not Developer ID notarized releases. If macOS blocks a build you have inspected and trust, use its **Privacy & Security → Open Anyway** flow. For your own distributable build, use Developer ID signing and notarization.

**Independent installation.** Rewind uses its own app identifier, Keychain service, URL scheme, and native data directories. Earlier builds used shared locations; this build starts a separate native workspace and does not copy or delete that older data. Set up accounts and permissions again. The browser companion keeps its existing workspace database.

## First run

1. Choose the capabilities you want. Start with chat and add integrations as needed.
2. Connect a model. For local chat, start Ollama and choose an installed model; first-run setup can offer a model matched to your Mac's memory.
3. Grant the permissions needed for your chosen features. You can return to setup later.
4. Send a simple chat request to check the model connection.
5. Open **Studio → Open Media Studio**. In the browser companion, use **Refresh models**, choose your local model, and select a sample workspace file.
6. Try **Ask**, then **Propose edits**. Review and approve a small change before exploring restore or media generation.

The companion starts with sample files and a pending proposal. For a new empty workspace, use the command in [Review, approve, and restore](#review-approve-and-restore).

## Local models and media setup

### Choose a local chat model

Install [Ollama for macOS](https://ollama.com/download/mac), start it, and pull a model:

```sh
ollama pull llama3.2:3b
ollama list
```

`llama3.2:3b` is a small text-model starting point already supported by the app. You can choose another installed Ollama model in Settings. Model quality, tool support, and memory use vary; larger models and longer contexts need more memory. Rewind does not require a proprietary model or a model hosted by this project.

In the native app, configure **Settings → Models → Offline mode (local model)** and select the model. In the companion, select it after **Refresh models**. The companion connects to Ollama at `127.0.0.1:11434` by default. For local-only Ollama operation, configure the Ollama process with `OLLAMA_NO_CLOUD=1` and use an installed local model.

### Set up image generation

Install [ComfyUI](https://docs.comfy.org/installation/desktop/macos) and start its server on port `8188`. Put an SD 1.5 or SDXL-compatible checkpoint in `ComfyUI/models/checkpoints/`, then select that checkpoint in Media Studio.

### Set up short-video generation

Install the [Wan 2.1 1.3B Text-to-Video files](https://comfyanonymous.github.io/ComfyUI_examples/wan/) in the corresponding ComfyUI folders:

| File | ComfyUI folder |
| --- | --- |
| `wan2.1_t2v_1.3B_fp16.safetensors` | `models/diffusion_models/` |
| `umt5_xxl_fp8_e4m3fn_scaled.safetensors` | `models/text_encoders/` |
| `wan_2.1_vae.safetensors` | `models/vae/` |

Use a current ComfyUI release with the built-in Create Video and Save Video nodes. The included workflow produces short clips of roughly two seconds. Generated files remain in ComfyUI's output directory and can be previewed or downloaded through Rewind.

For different local service ports, launch the companion manually:

```sh
python3 Companion/app.py --ollama-port 11434 --comfy-port 8188 --open
```

[Full companion and media setup guide](Companion/README.md)

## Review, approve, and restore

The browser companion keeps imported text in a SQLite workspace. It does not edit arbitrary files on your Mac in place.

1. **Stage** an import, manual change, or model-proposed edit.
2. **Inspect** the unified diff in Review queue.
3. **Approve** to apply the change and save the previous version, or **reject** to leave the file unchanged.
4. **Restore** by staging a previous snapshot and reviewing that proposal.
5. **Export** approved workspace files as a ZIP, or download the activity log as JSON.

If a file changes after a proposal is created, the stale proposal is prevented from overwriting the newer content.

To create an empty workspace in a separate database, run from the repository root:

```sh
python3 Companion/app.py --empty --database ./my-workspace.sqlite3 --open
```

Native shell snapshots are separate from companion snapshots. The native shell uses a shadow Git repository and excludes build output and dependency directories. Its gates depend on the execution route: chat shell requests use approvals, while agent workers and macro/workflow shell steps have different controls. At the default guarded setting, the MCP shell tool refuses gated commands. Agent workers run without permission prompts, and macro/workflow shell steps skip the shell gates. The CLI shell asks for confirmation unless `--yes` is supplied. Snapshot restore covers tracked files; it does not undo remote actions such as a publish or deployment.

## The command line

The native CLI is bundled inside the app. Its executable is `rewind-cli`:

```sh
"/Applications/Rewind Agent.app/Contents/MacOS/rewind-cli" status --json
"/Applications/Rewind Agent.app/Contents/MacOS/rewind-cli" doctor
"/Applications/Rewind Agent.app/Contents/MacOS/rewind-cli" setup
```

Use `status` to inspect configuration, `doctor` to diagnose missing setup, and `setup` for onboarding. The CLI also provides an MCP bridge and commands for the native tool surfaces. [Command grammar and availability](Rewind-Mac/docs/cli-grammar.md)

For the browser companion, run from source or build its portable Python archive:

```sh
python3 Companion/app.py --open
python3 Companion/build.py
python3 Companion/dist/rewind-agent.pyz --help
```

The standalone companion defaults to `http://127.0.0.1:3000`. The native launcher chooses an available local port automatically.

## Architecture and data storage

![Rewind Agent architecture: the native macOS app starts Media Studio Launcher, which launches the Python browser companion. The companion uses SQLite for files and snapshots, Ollama for chat and edit proposals, and ComfyUI for image and video generation.](docs/media/rewind-architecture-radial.gif)

### How the parts work together

**Native app.** The Swift app provides the Command Panel, Mac integrations, shell approvals, model connections, and bundled CLI.

**Browser workspace.** Media Studio Launcher starts the Python companion and opens it in your browser. The companion listens on local loopback by default.

**Local services.** SQLite stores workspace files, proposals, snapshots, and activity. Ollama handles local chat and edit proposals. ComfyUI renders images and video.

### Where your data lives

- **Native workspace:** `~/Library/Application Support/Rewind/` and `~/.rewind/`.
- **Credentials:** macOS Keychain, under the service `io.github.durgaprasadmr.rewind`.
- **Companion workspace:** `~/.rewind-workbench/workspace.sqlite3`, or the database selected with `--database`.
- **Companion conversation:** the current browser session.
- **Generated media:** ComfyUI's local output directory.

Native and companion workspaces are separate. Opening Media Studio does not automatically import native project files.

## Permissions and privacy

Enable the permissions needed for the native features you use. Nine permissions under eight macOS switches: System audio capture is the same Screen & System Audio Recording switch as Screen Recording, so Settings, General lists eight rows. Of these, only five are required by anything at all; the others add optional capabilities.

| Permission | Required by | What refusing costs you |
|---|---|---|
| Microphone | Meetings | Voice input in Chat and Reactor |
| System audio capture | Meetings | Nothing else. This is the other half of the call, not your mic |
| Screen Recording | Focus log | Screen context in Chat |
| Calendar | Calendar | The agenda on Today, calendar tools in Chat and Reactor |
| Contacts | Contacts | Contact lookup in Chat |
| Automation | Nothing | Commands, and app control from Chat |
| Accessibility | Nothing | Window and selection awareness in Chat, and detail in Focus log |
| Notifications | Nothing | Alerts from Schedules, Workflows and Focus log |
| Full Disk Access | Nothing | Jax Command, one BETA surface, and nothing else anywhere |

With an installed local model, chat inference runs in Ollama. When you select a hosted provider, that provider receives the content sent to it. Native mail, research, weather, and other integrations may contact their own services. Focus log sends screenshots to Anthropic when enabled; optional wake-word and ElevenLabs speech features also use external services. Meeting transcription uses on-device WhisperKit.

The native app is not App Sandbox restricted. Its file and shell protections are implemented in the application, and different automation routes have different limits. The file reader applies root allowlists, sensitive-path denials, size limits, secret scanning, and an audit log. Those file-reader checks do not give every shell or agent execution route the same restrictions. The full [security model](Rewind-Mac/SECURITY.md) documents these boundaries.

## Build from source

On an Apple silicon Mac with Xcode 16+, Swift 6+, and Python 3.10+:

```sh
git clone https://github.com/durgaprasad-mr/rewind-agent.git
cd rewind-agent
./scripts/build-macos.sh
```

The script compiles the native app and CLI, packages the Python companion, verifies the app signature, and writes `dist/rewind-agent-macos-arm64.zip`. It does not install the app automatically.

To use your own signing identity:

```sh
security find-identity -v -p codesigning
REWIND_SIGN_ID="your-signing-identity" ./scripts/build-macos.sh
```

Without `REWIND_SIGN_ID`, the script uses ad-hoc signing. Developer ID distribution also requires notarization, which this packaging script does not perform.

## Tests and verification

Run the companion tests from its directory:

```sh
cd Companion
python3 -m pip install playwright==1.62.0
python3 -m playwright install chromium
python3 -m unittest discover -v -p 'test_*.py'
```

For the native suite, run on a configured Mac from the repository root:

```sh
cd Rewind-Mac
swift test
python3 scripts/check-contract.py
```

The [build workflow](.github/workflows/build-rewind.yml) runs companion HTTP and Chromium tests, CLI launcher tests, and focused native Swift tests for identity, onboarding, permissions, approvals, snapshots, and secret scanning. It also builds the native arm64 app on macOS, launches the packaged executable, and checks its CLI status. The startup report is available as a workflow artifact.

A real local `llama3.2:3b` session in Chromium on Linux CPU verified selected-file chat, a staged edit, explicit approval, and restoration of the original file bytes. Automated media tests use a test server; they do not establish that a real image or video model renders successfully.

Before distributing a native release, test first-run setup, a local chat turn, shell approval, and opening the bundled Media Studio on an Apple silicon Mac. Check an image render and a video render with the installed ComfyUI models. These interactive release checks are still outstanding; the existing recording covers the browser workspace.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| No local models appear | Start Ollama, run `ollama list`, install a model, then click **Refresh models**. Check the configured Ollama port. |
| Media Studio cannot start | Check `python3 --version` reports 3.10 or newer. If the bundled archive is missing, rebuild with `scripts/build-macos.sh`. |
| Browser companion port is occupied | Run `python3 Companion/app.py --port 3001 --open`. The native launcher already selects a free port. |
| ComfyUI is unavailable | Start ComfyUI and check its port; pass `--comfy-port` when launching the companion manually if needed. `GET /api/health` on the companion reports whether Ollama and ComfyUI are reachable. |
| Image checkpoint is missing | Install a compatible checkpoint under `models/checkpoints/` and select it in Media Studio. |
| Video job fails | Check all three Wan model files, the required video nodes, and available memory. Inspect ComfyUI's error output. |
| Proposed edit cannot be applied | The file may have changed since the proposal was created. Inspect the current file and generate a fresh proposal. |
| Changes are missing from your original folder | Companion edits live in its database. Export the approved files as a ZIP to use them elsewhere. |
| Permissions are requested again after rebuilding | Ad-hoc signing can change the app identity seen by macOS. Use a consistent signing identity for development. |
| Native feature needs setup | Run the bundled CLI's `doctor` command and inspect the feature's setup requirements. |

## Questions

**Does every feature work offline?** Local chat and local media generation can run after models are installed. Connected accounts, web tools, hosted providers, and some native features still need network services.

**Do I need an API key?** Local Ollama chat and local ComfyUI rendering do not need a hosted model API key. Provider-dependent features use your own credentials and may incur provider charges.

**Is the light dashboard the native Mac interface?** It is the bundled browser companion. The native Swift app has its own Command Panel and tool panes, and launches the companion when you open Media Studio.

**Can I use only the companion?** Yes. Run `python3 Companion/app.py --open` with Python 3.10+. Add Ollama for local chat and ComfyUI for generation. Native macOS integrations remain in the Mac app.

**Are the screenshots real?** Yes. They were recorded from the running companion. The captions explain which workflow each capture shows. The walkthrough includes a sample approval; the separate edit screenshots show a model-generated proposal.

**Can I change or extend the app?** Yes. The Swift package includes shell, orchestration, setup, and MCP modules. The companion is Python with static browser assets. Run the relevant tests when changing either part.

## Repository layout

Start with the component you want to explore. Each link opens its source or guide.

### Native macOS app

[Rewind-Mac](Rewind-Mac/) contains the Swift package and native modules.

- [App and Command Panel](Rewind-Mac/Sources/Rewind/) — native interface and Media Studio launcher.
- [Shell core](Rewind-Mac/Sources/RewindShellCore/) — shell sessions, approval gates, and snapshot storage.
- [Agent core](Rewind-Mac/Sources/RewindAgentCore/) — agent orchestration.
- [Native tests](Rewind-Mac/Tests/) — Swift test suites.
- [Developer guides](Rewind-Mac/docs/) — CLI grammar, contracts, and feature documentation.

### Browser workspace and Media Studio

[Companion](Companion/) contains the Python server and browser interface.

- [Server](Companion/app.py) — local HTTP entry point.
- [Interface and media](Companion/static/) — browser assets and recorded demonstrations.
- [Local-agent tests](Companion/test_agent.py) — chat and proposal checks.
- [Media tests](Companion/test_media.py) — media workflow checks.
- [Workspace tests](Companion/test_workspace.py) — approvals, snapshots, exports, and file boundaries.
- [Browser tests](Companion/test_browser.py) — interface workflows and regression checks.

### Builds and supporting material

- [macOS packaging](scripts/build-macos.sh) — build and sign the native app.
- [GitHub Actions](.github/workflows/) — automated tests and builds.
- [Recorded demonstrations](docs/rewind-proof/) — local-model sessions and restore evidence.
- [Experimental iOS source](RewindPhone/) — development source, not a verified iPhone release.

## License

Rewind Agent is MIT licensed. Model weights and dependencies retain their own license terms. [License](LICENSE) · [Dependency notices](THIRD-PARTY-NOTICES.md) · [Companion license](Companion/LICENSE)
