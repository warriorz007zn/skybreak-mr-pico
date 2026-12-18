"""Check the MR source identity. Use --write after changing game inputs."""

import argparse
import hashlib
import json
from pathlib import Path

from build_apk import DATA_DIRS, PROJECT, VENDORS_SHA256, digest

OUTPUT = PROJECT / "build_fingerprint.json"
ENGINE = "4.6.3.stable.official.7d41c59c4"
VERSION = "0.3.1"
BUILD = f"skybreak-mr-pico-{VERSION}"
ROOT_FILES = {"project.godot", "export_presets.cfg", "boss_geometry_data.json",
              "audio_cue_defaults.json", "assets/FONT-LICENSE.txt"}
EXTENSIONS = {".gd", ".gdshader", ".gdshaderinc", ".hdr", ".jpg", ".jpeg", ".java", ".uid", ".tscn", ".tres", ".res", ".scn",
              ".import", ".glb", ".gltf", ".png", ".svg", ".webp", ".ogg",
              ".wav", ".mp3", ".ttf", ".otf"}


def inventory(folder: Path):
    for path in sorted(folder.iterdir()):
        key = path.relative_to(PROJECT).as_posix()
        if path.name.startswith(".") or key in {"android", "addons"}:
            continue
        if path.is_symlink():
            raise SystemExit(f"Cannot fingerprint a link: {key}")
        if path.is_dir():
            yield from inventory(path)
        elif (key in ROOT_FILES or path.suffix in EXTENSIONS or
              path.suffix == ".json" and path.parent.relative_to(PROJECT).as_posix() in DATA_DIRS):
            yield key, digest(path)


def expected():
    for name, line in (("project.godot", f'config/version="{VERSION}"'),
                       ("export_presets.cfg", f'version/name="{VERSION}"')):
        if line not in (PROJECT / name).read_text(encoding="utf-8").splitlines():
            raise SystemExit(f"Inconsistent MR version: {name}")
    sources = dict(inventory(PROJECT))
    if missing := ROOT_FILES - sources.keys():
        raise SystemExit(f"Missing inputs: {sorted(missing)}")
    identity = {"format": 1, "engine": ENGINE, "sources": sources,
                "vendors_archive_sha256": VENDORS_SHA256}
    raw = json.dumps(identity, sort_keys=True, separators=(",", ":")).encode()
    return {**identity, "build": BUILD, "build_id": BUILD, "build_kind": "contest",
            "fingerprint": hashlib.sha256(raw).hexdigest(),
            "stage": 1, "target": "PICO Space Pro"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true")
    args = parser.parse_args()
    data = expected()
    content = json.dumps(data, sort_keys=True, indent=2) + "\n"
    if args.write:
        OUTPUT.write_text(content, encoding="utf-8")
    elif not OUTPUT.is_file() or OUTPUT.read_text(encoding="utf-8") != content:
        raise SystemExit("Stale sky-break-godot/build_fingerprint.json. Run fingerprint.py --write.")
    print(BUILD, len(data["sources"]), "inputs", data["fingerprint"])


if __name__ == "__main__":
    main()
