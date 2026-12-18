# Rewind Agent

An open-source local AI workbench for macOS. Chat with an Ollama model, select workspace files for context, and ask for proposed edits. Inspect the changes and approve or reject each one. Applying a change saves the previous version so you can restore it later.

![Rewind Agent review queue in the light theme](static/media/review-queue.png)

## Run on macOS

Requirements for the local agent are Python 3.10 or newer and [Ollama for macOS](https://ollama.com/download/mac). Start Ollama and pull a local model, for example:

```sh
ollama pull llama3.2:3b
```

Choose an Ollama model that fits your available memory. For offline inference, use an installed model and configure Ollama with `OLLAMA_NO_CLOUD=1`. The Workbench connects to Ollama over loopback on port 11434 by default. Use `--ollama-port` if you changed the port.

From this repository, open the Workbench in your default browser:

```sh
python3 app.py --open
```

In **Local agent**, choose an installed model and select up to eight files. Use **Ask** for a chat response or **Propose edits** to stage changes. File edits require approval in **Review queue**. The conversation stays in the current browser session, while staged edits and the review log are saved to the workspace.

The default workspace starts with two sample files and a pending change. To start an empty workspace in a separate database, run:

```sh
python3 app.py --empty --database ./my-workspace.sqlite3
```

## Run the packaged build

Download `rewind-agent.pyz` and run it with Python 3.10 or newer:

```sh
python3 rewind-agent.pyz --open
```

To build the package, run `python build.py`. To build an unsigned macOS launcher ZIP as well, run `python build.py --mac-app`. Extract `dist/rewind-agent-macos.zip` and open **Rewind Agent.app** to launch the local server in your browser. The launcher uses your installed Python and Ollama. For a Terminal launch, use the `.pyz` above.

GitHub Actions builds and verifies the package on pushes and pull requests to `main`. Open a successful **Build Rewind Agent** run to download the package from **Artifacts**.

## Generate images and videos locally

Install [ComfyUI](https://docs.comfy.org/installation/desktop/macos) and run it on the same Mac. Rewind Agent connects to its local server on port 8188 by default. For a ComfyUI instance on another port, launch from Terminal with, for example, `python3 rewind-agent.pyz --comfy-port 8000 --open`.

- **Images** use an installed SD 1.5 or SDXL-compatible checkpoint. Put the checkpoint in ComfyUI’s `models/checkpoints/` directory and choose it in **Media Studio**.
- **Short videos** use [Wan 2.1 1.3B Text-to-Video](https://comfyanonymous.github.io/ComfyUI_examples/wan/). Install `wan2.1_t2v_1.3B_fp16.safetensors` under `models/diffusion_models/`, `umt5_xxl_fp8_e4m3fn_scaled.safetensors` under `models/text_encoders/`, and `wan_2.1_vae.safetensors` under `models/vae/`. Use a current ComfyUI release with the built-in Create Video and Save Video nodes.
- Choose a prompt, aspect ratio, and optional seed, then queue the render (or press Ctrl/Cmd+Enter). Drafts are kept while you move between views; use **Clear draft** to start over. A queued render can be cancelled from its card. Video readiness checks every required ComfyUI node and model file before submission and names anything missing. Jobs update as ComfyUI queues and renders them. Review and download each result in Rewind Agent. Video renders are roughly two seconds long. Render time varies with hardware and model size.

## Workspace tools

- **Local agent**. Chat about selected files and stage model-proposed edits for review.
- **Overview**. See daily activity for the last 7 or 30 days alongside counts for pending edits, files, and snapshots.

- **Review queue**. Stage edits, additions, and removals. Apply or reject them after reviewing a unified diff.
- **Files**. Search file names and contents, edit workspace text, or import one UTF-8 text file at a time. Approve the import through the same queue. Export approved files as a ZIP.
- **Snapshots**. Stage a restore from any previous approved change. An intervening edit prevents a stale proposal from overwriting newer content.
- **Activity**. Review changes and download an audit log as JSON.
- **Media Studio**. Queue text-to-image PNGs and short text-to-video MP4s through local ComfyUI, with draft preservation and queued-job cancellation.
- **Health check**. `GET /api/health` reports whether Ollama and ComfyUI are reachable from the companion.
- **Media gallery**. View screenshots and a walkthrough recorded in Rewind Agent.

Workspace data lives in SQLite at `~/.rewind-workbench/workspace.sqlite3` unless you supply `--database`. Edits apply to imported files in that workspace. Export the ZIP to use the files elsewhere. The server listens on loopback by default. The app runs in your browser and the model runs in Ollama. Media Studio uses a separate local ComfyUI process, and generated files remain in its output directory.

## Media

The included screenshots and [walkthrough](static/media/workbench-walkthrough.mp4) show Rewind Agent running in its light theme, including a real response from Rewind Local 2B through Ollama.

## License

Rewind Agent is available under the [MIT License](LICENSE).
