# Rewind Agent 3.5.0 verification

The native source is based on [Grux v3.4.0](https://github.com/dotcomjack/grux/releases/tag/v3.4.0) at `d0fbafeb7023939836190eb4d7d6e00a3e14c08d`. Rewind's bundled browser companion runs separately from the native Swift UI.

## Upstream references

| Original material | What it shows |
|---|---|
| [Grux first-run recording](media/first-run.gif) | Model setup, local chat, and the shell approval prompt |
| [Grux Command Panel](screenshots/command-panel.png) | The upstream native dashboard |
| [Grux side pane](screenshots/panel-with-pane.png) | The upstream native app with a secondary feature open |
| [Optimize Grux](screenshots/optimize-card.png) | The upstream customization workflow |
| [Grux Local model card and published measurements](https://github.com/dotcomjack/grux-local/blob/c90027e07ff052170f3e9afe15e490f5026869cf/README.md) | Original Apple silicon measurements and how the model was evaluated |
| [Grux Local machine-readable results](https://github.com/dotcomjack/grux-local/blob/c90027e07ff052170f3e9afe15e490f5026869cf/results/v1.json) | Per-task counts, evaluation settings, and model provenance |

These screens and evaluation results are credited to DotcomJack and describe Grux and Grux Local.

## Recorded in Rewind Agent

I ran the bundled Python companion on Linux x86_64 with Ollama 0.40.22 and the published `gruxai.com/grux/grux-local:2b` model. The model digest, prompt, and reply are in the [chat log](rewind-proof/grux-local-run.json).

| Capture | What it verifies |
|---|---|
| [Live recording](../Companion/static/media/workbench-walkthrough.mp4) | Selecting a file, receiving a real Grux Local reply, applying a sample edit, and opening its snapshot |
| [Grux Local chat](../Companion/static/media/local-agent.png) | An installed Grux Local 2B model reads the selected launch checklist and summarizes it |
| [Model-generated edit in review](rewind-proof/grux-local-edit-review.png) | Grux Local proposes an added checklist item, which stays pending until approval |
| [Snapshot after approval](rewind-proof/grux-local-edit-snapshot.png) | The applied edit has a restorable prior version |
| [Edit and restore run log](rewind-proof/grux-local-edit-run.json) | The restored file’s SHA-256 matches the original file byte for byte |

The live recording shows a seeded edit for its review walkthrough. The separate edit screenshots and run log record a real Grux Local proposal and restore. These captures verify the companion on Linux. They do not verify the native macOS UI.

## Native verification on a Mac

Build with `./scripts/build-macos.sh` on Apple silicon. Open Rewind Agent, use first-run setup to select Grux Local, and check a local chat turn. Open **Media Studio** from the Command Panel and check that the bundled browser companion opens. For a native screenshot, press **Shift–Command–4**, then **Space**, and click the Rewind Agent window. The native Swift app still needs a run on Apple silicon to verify these steps.
