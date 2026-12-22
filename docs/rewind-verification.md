# Rewind Agent 3.5.0 verification

Rewind Agent's bundled browser companion runs separately from the native Swift UI. This page records what has been verified, and how.

## Recorded in Rewind Agent

I ran the bundled Python companion on Linux x86_64 with Ollama 0.40.22 and the published `gruxai.com/grux/grux-local:2b` model. The model digest, prompt, and reply are in the [chat log](rewind-proof/rewind-local-run.json).

| Capture | What it verifies |
|---|---|
| [Live recording](../Companion/static/media/workbench-walkthrough.mp4) | Selecting a file, receiving a real Rewind Local reply, applying a sample edit, and opening its snapshot |
| [Rewind Local chat](../Companion/static/media/local-agent.png) | An installed Rewind Local 2B model reads the selected launch checklist and summarizes it |
| [Model-generated edit in review](rewind-proof/rewind-local-edit-review.png) | Rewind Local proposes an added checklist item, which stays pending until approval |
| [Snapshot after approval](rewind-proof/rewind-local-edit-snapshot.png) | The applied edit has a restorable prior version |
| [Edit and restore run log](rewind-proof/rewind-local-edit-run.json) | The restored file’s SHA-256 matches the original file byte for byte |

The live recording shows a seeded edit for its review walkthrough. The separate edit screenshots and run log record a real Rewind Local proposal and restore. These captures verify the companion on Linux. They do not verify the native macOS UI.

## Native verification on a Mac

Build with `./scripts/build-macos.sh` on Apple silicon. Open Rewind Agent, use first-run setup to select Rewind Local, and check a local chat turn. Open **Media Studio** from the Command Panel and check that the bundled browser companion opens. For a native screenshot, press **Shift–Command–4**, then **Space**, and click the Rewind Agent window. The native Swift app still needs a run on Apple silicon to verify these steps.
