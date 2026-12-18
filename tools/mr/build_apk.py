"""Build a signed ARM64 APK without modifying the source project.

Requires Python 3.10+, Godot 4.6.3 with matching Android source templates,
Godot Android editor settings (JDK, SDK, debug key), and Android build-tools
36.1.0 on PATH. Only files in the checked project inventory are staged.
"""

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from urllib.request import urlopen
from zipfile import ZipFile

PROJECT = Path(__file__).resolve().parents[2] / "sky-break-godot"
VENDORS = "https://github.com/GodotVR/godot_openxr_vendors/releases/download/5.2.1-stable/godotopenxrvendorsaddon.zip"
VENDORS_SHA256 = "feeac18cae3274b007607ddd032bdf4aaf3f1f60cba13619b7d7e02019dee2f8"
EXTENSION = "addons/godotopenxrvendors/plugin.gdextension"
DATA_DIRS = ("combat", "combat/bodies", "combat/patterns")


def digest(path):
    sha = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            sha.update(chunk)
    return sha.hexdigest()


def stage_project(stage):
    # The inventory excludes the editor cache, local credentials and unrelated files.
    manifest = PROJECT / "build_fingerprint.json"
    sources = json.loads(manifest.read_text(encoding="utf-8"))["sources"]
    for key, expected in sources.items():
        path = PROJECT / key
        if path.is_symlink() or not path.resolve().is_relative_to(PROJECT) or digest(path) != expected:
            raise SystemExit(f"Invalid project input: {key}")
        dest = stage / key
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(path, dest)
    shutil.copyfile(manifest, stage / manifest.name)


def add_vendors(stage, archive):
    if archive is None:
        archive = stage.parent / "vendors.zip"
        with urlopen(VENDORS, timeout=90) as response, archive.open("wb") as output:
            shutil.copyfileobj(response, output)
    if digest(archive) != VENDORS_SHA256:
        raise SystemExit("OpenXR Vendors 5.2.1 archive checksum mismatch.")
    with ZipFile(archive) as vendors:
        vendors.extractall(stage.parent)
    # Load the native plugin on editor startup. A hot load during first scan
    # can crash Godot 4.6.3 on exit before the first export.
    (stage / ".godot").mkdir()
    (stage / ".godot/extension_list.cfg").write_text("res://" + EXTENSION + "\n", encoding="utf-8")


def run_editor(command):
    # An editor import can report errors through stderr and still exit 0.
    with subprocess.Popen(command, stderr=subprocess.STDOUT, stdout=subprocess.PIPE,
                          text=True, encoding="utf-8", errors="replace") as editor:
        errors = []
        for line in editor.stdout:
            print(line, end="")
            if "ERROR:" in line:
                errors.append(line.strip())
        status = editor.wait()
    if status or errors:
        raise SystemExit(f"Godot failed (exit {status}): " + "\n".join(errors))


def verify(apk, stage):
    subprocess.run(["apksigner", "verify", "--verbose", str(apk)], check=True)
    subprocess.run(["zipalign", "-c", "-P", "16", "4", str(apk)], check=True)
    preset = dict(line.split("=", 1) for line in (stage / "export_presets.cfg").read_text().splitlines()
                  if line.startswith("version/") and "=" in line)
    identity = subprocess.check_output(["aapt", "dump", "badging", str(apk)], text=True).splitlines()[0]
    for key, version in (("versionCode", preset["version/code"]),
                         ("versionName", preset["version/name"].strip('"'))):
        if f"{key}='{version}'" not in identity:
            raise SystemExit(f"Unexpected {key}: {identity}")
    print(identity)
    manifest = subprocess.check_output(["aapt", "dump", "xmltree", str(apk), "AndroidManifest.xml"])
    for field in ("com.warriorz007zn.skybreakmr", "org.khronos.openxr.intent.category.IMMERSIVE_HMD",
                  "org.khronos.openxr.permission.OPENXR", "pvr.app.type", "pvr.sdk.version",
                  "handtracking", "Hand_Tracking_HighFrequency", "com.picovr.permission.HAND_TRACKING"):
        if f'"{field}"'.encode() not in manifest:
            raise SystemExit(f"Missing Android manifest entry: {field}")
    with ZipFile(apk) as package:
        entries = set(package.namelist())
        libs = {item.split("/")[1] for item in entries if item.startswith("lib/")}
        if libs != {"arm64-v8a"} or b"--xr_mode_openxr" not in package.read("assets/_cl_"):
            raise SystemExit("Expected ARM64 OpenXR package.")
        if b"res://mr/space.tscn" not in package.read("assets/project.binary"):
            raise SystemExit("Missing MR startup scene in the exported Godot settings.")
        for path in entries:
            if path.endswith((".java", ".html", ".keystore", ".jks", ".p12", ".pem", ".zip")):
                raise SystemExit(f"Unexpected APK resource: {path}")
        inventory = json.loads((stage / "build_fingerprint.json").read_text(encoding="utf-8"))["sources"]
        scripts = {"assets/" + Path(name).with_suffix(".gdc").as_posix()
                   for name in inventory if name.endswith(".gd")}
        compiled = {entry for entry in entries if entry.startswith("assets/")
                    and entry.endswith(".gdc") and not entry.startswith("assets/addons/")}
        if compiled != scripts:
            raise SystemExit(f"Unexpected script inventory: {sorted(compiled ^ scripts)}")
        if not any(b"Lcom/warriorz007zn/skybreakmr/SkyBreakReport;" in package.read(name)
                   for name in entries if name.startswith("classes") and name.endswith(".dex")):
            raise SystemExit("Android performance report writer is missing.")
        required = {"lib/arm64-v8a/" + lib for lib in (
            "libgodot_android.so", "libopenxr_loader.so", "libgodotopenxrvendors.so")}
        required.update({"assets/" + EXTENSION, "assets/mr/space.tscn.remap", "assets/mr/space.gdc",
                         "assets/mr/hand_pointer.gdc", "assets/mr/stereo_stage.gdc", "assets/boss_geometry_data.json",
                         "assets/audio_cue_defaults.json",
                         "assets/build_fingerprint.json"})
        required.update({"assets/mr/coast_atlas.res", "assets/mr/ocean.res",
                         "assets/mr/harbor_targets.res", "assets/assets/MRReadSupplement.otf.import"})
        for source in ("f16.glb-", "mig29.glb-", "su25.glb-", "mirage2000.glb-",
                       "a10.glb-", "f14.glb-", "ka52.glb-", "ah1z.glb-", "s300.glb-",
                       "t72.glb-", "boss_parts.glb-", "white_swan_robot_r26.glb-",
                       "hangar.glb-", "hangar_radiance.hdr-", "hangar_contact.png-", "MRReadSupplement.otf-"):
            if not any(name.startswith("assets/.godot/imported/" + source) for name in entries):
                raise SystemExit(f"Missing imported asset: {source}")
        sources = ["build_fingerprint.json", "assets/FONT-LICENSE.txt"]
        sources.extend(key for key in inventory if key.endswith(".json"))
        for pattern in ("*.gdshader", "*.gdshaderinc", "*.res"):
            sources.extend(path.relative_to(stage).as_posix() for path in (stage / "mr").glob(pattern))
        for key in sources:
            if "assets/" + key not in entries:
                raise SystemExit(f"Missing runtime data: {key}")
            if package.read("assets/" + key) != (stage / key).read_bytes():
                raise SystemExit(f"Unexpected APK contents: {key}")
        for folder in DATA_DIRS:
            files = list((stage / folder).glob("*.json"))
            if not files:
                raise SystemExit(f"Missing runtime data: {folder}")
            required.update("assets/" + path.relative_to(stage).as_posix() for path in files)
        if missing := required - entries:
            raise SystemExit(f"Missing APK resources: {sorted(missing)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="APK path outside sky-break-godot")
    parser.add_argument("--godot", default="godot", help="Godot 4.6.3 executable")
    parser.add_argument("--vendors-zip", type=Path, help="Local godotopenxrvendorsaddon.zip (5.2.1-stable)")
    parser.add_argument("--release", action="store_true",
                        help="Use Godot's optimized template with GODOT_ANDROID_KEYSTORE_RELEASE_* credentials")
    args = parser.parse_args()
    output = args.output.resolve()
    if output.is_relative_to(PROJECT) or output.suffix.lower() != ".apk":
        parser.error("Choose an .apk path outside the project.")
    version = subprocess.check_output([args.godot, "--version"], text=True).strip()
    if not version.startswith("4.6.3.stable"):
        parser.error(f"Expected Godot 4.6.3, found {version}.")
    subprocess.run([sys.executable, "-B", str(Path(__file__).with_name("fingerprint.py"))], check=True)
    with tempfile.TemporaryDirectory(prefix="skybreak-mr-") as temp:
        stage = Path(temp) / "asset"
        stage_project(stage)
        add_vendors(stage, args.vendors_zip)
        apk = Path(temp) / "game.apk"
        godot = [args.godot, "--headless", "--path", str(stage)]
        run_editor([*godot, "--import"])
        # Godot overlays the template on this staging directory at export.
        source = stage / "android/build/src/main/java/com/warriorz007zn/skybreakmr"
        source.mkdir(parents=True, exist_ok=True)
        (stage / "android/build/.gdignore").touch()
        shutil.copyfile(stage / "mr/SkyBreakReport.java", source / "SkyBreakReport.java")
        run_editor([*godot, "--install-android-build-template",
                    "--export-release" if args.release else "--export-debug", "PICO Space Pro", str(apk)])
        verify(apk, stage)
        output.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(apk, output)
    print(f"{digest(output)}  {output}")


if __name__ == "__main__":
    main()
