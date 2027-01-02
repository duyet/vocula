"""Check registry/v1.json before it reaches every Mac. See "The model registry" in CONTRIBUTING.md.

Usage: uv run --project engine python registry/check.py [the file it replaces]
"""

import json
import sys
from pathlib import Path

from jsonschema import Draft202012Validator

from vocula import __version__, registry

HERE = Path(__file__).resolve().parent


def check(old: Path | None) -> None:
    content = (HERE / "v1.json").read_text()
    schema = json.loads((HERE / "v1.schema.json").read_text())
    Draft202012Validator.check_schema(schema)
    # Stricter than the app, which has to live with choices that a later version adds.
    data = json.loads(content)
    Draft202012Validator(schema).validate(data)

    for name, shipped in (("v1.json", registry.SHIPPED), ("v1.schema.json", registry.SCHEMA)):
        if (HERE / name).read_bytes() != shipped.read_bytes():
            sys.exit(f"The engine has another copy: cp registry/{name} {shipped.relative_to(HERE.parent)}")

    runs = registry.specs(registry.read(content))
    for build in (build for model in data["models"] for build in model["builds"]):
        newer = registry.numbers(build["needs_vocula"]) > registry.numbers(__version__)
        if build["runtime"] == "mlx" and not newer and build["id"] not in runs:
            sys.exit(f"{build['id']} cannot run in Vocula {__version__}: see its adapter, its devices and its owners.")

    if old and old.read_text() != content:
        before = json.loads(old.read_text())
        if data["serial"] <= before["serial"]:
            sys.exit(f"The file changed, so its serial has to be higher than {before['serial']}. Apps refuse a lower one.")
        builds = {build["id"]: build for model in data["models"] for build in model["builds"]}
        for build in (build for model in before["models"] for build in model["builds"]):
            # People have it. Without its entry, nothing would say what those files are.
            if build["id"] not in builds:
                sys.exit(f"{build['id']} is gone: withdraw its model instead.")
            now = {part["repo"]: part for part in builds[build["id"]]["parts"]}
            for part in build["parts"]:
                if part["repo"] not in now:
                    sys.exit(f"{build['id']} no longer uses {part['repo']}: give the new files a build of their own.")
                if now[part["repo"]]["revision"] == part["revision"] and now[part["repo"]]["files"] != part["files"]:
                    sys.exit(f"The files of {part['repo']} changed, but not its commit: Macs that have it would lose it.")
    print(f"Serial {data['serial']}: {len(runs)} builds run in Vocula {__version__}.")


check(Path(sys.argv[1]) if sys.argv[1:] else None)
