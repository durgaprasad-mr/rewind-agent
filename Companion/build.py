"""Package Rewind Agent as a Python zip application."""
import argparse
from pathlib import Path
import shutil
import tempfile
import zipapp
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, nargs="?", default=ROOT / "dist" / "rewind-agent.pyz")
    parser.add_argument("--mac-app", action="store_true", help="Also create an unsigned macOS app ZIP.")
    args = parser.parse_args()
    target = args.output.resolve()
    if target.suffix != ".pyz":
        parser.error("the output filename must end in .pyz")
    target.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=target.parent) as directory:
        staging = Path(directory) / "app"
        staging.mkdir()
        shutil.copy2(ROOT / "app.py", staging / "__main__.py")
        for module in ("agent.py", "media.py"):
            shutil.copy2(ROOT / module, staging / module)
        shutil.copytree(ROOT / "static", staging / "static")
        for filename in ("README.md", "LICENSE", "THIRD_PARTY_LICENSE.txt"):
            shutil.copy2(ROOT / filename, staging / filename)
        archive = Path(directory) / target.name
        zipapp.create_archive(staging, archive, interpreter="/usr/bin/env python3", compressed=True)
        archive.replace(target)
        if args.mac_app:
            bundle_zip = Path(directory) / "rewind-agent-macos.zip"
            bundle = Path("Rewind Agent.app") / "Contents"
            with ZipFile(bundle_zip, "w", ZIP_DEFLATED) as zipped:
                zipped.write(ROOT / "macos" / "Info.plist", bundle / "Info.plist")
                zipped.write(ROOT / "macos" / "launch", bundle / "MacOS" / "launch")
                zipped.write(target, bundle / "Resources" / "rewind-agent.pyz")
                zipped.write(ROOT / "LICENSE", bundle / "Resources" / "LICENSE")
            bundle_zip.replace(target.parent / bundle_zip.name)
            print(target.parent / bundle_zip.name)
    print(target)


if __name__ == "__main__":
    main()
