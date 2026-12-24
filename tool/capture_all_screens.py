# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow==12.3.0"]
# ///
"""Capture Pathwise on Pixel_8 plus deterministic, isolated Flutter states."""

from datetime import datetime
from pathlib import Path
import io
import json
import os
import re
import shutil
import subprocess
import time
import xml.etree.ElementTree as ET

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = "com.shenmareparas.pathwise.debug"
WIDTH = 540


def run(*args, **kwargs):
    return subprocess.check_output(args, cwd=ROOT, timeout=180, **kwargs)


class Device:
    def __init__(self):
        sdk = Path(os.environ.get("ANDROID_HOME", Path.home() / "Library/Android/sdk"))
        adb = shutil.which("adb") or str(sdk / "platform-tools/adb")
        for line in run(adb, "devices").decode().splitlines():
            if re.fullmatch(r"emulator-\d+\s+device", line):
                serial = line.split()[0]
                if run(adb, "-s", serial, "emu", "avd", "name").decode().splitlines()[0] == "Pixel_8":
                    self.command = (adb, "-s", serial)
                    return
        raise RuntimeError("Pixel_8 must be running.")

    def adb(self, *args):
        return run(*self.command, *args)

    def nodes(self):
        result = self.adb("shell", "uiautomator", "dump", "--compressed", "/data/local/tmp/pathwise-capture.xml")
        if b"dumped to" not in result:
            raise LookupError(result.decode().strip() or "No fresh Android UI hierarchy")
        root = ET.fromstring(self.adb("shell", "cat", "/data/local/tmp/pathwise-capture.xml"))
        return [node.attrib for node in root.iter("node") if node.get("package") == PACKAGE]

    def find(self, pattern):
        for node in self.nodes():
            label = node.get("content-desc") or node.get("text", "")
            if re.search(pattern, label, re.I):
                return list(map(int, re.findall(r"\d+", node["bounds"])))
        raise LookupError(pattern)

    def tap(self, pattern):
        left, top, right, bottom = self.find(pattern)
        self.adb("shell", "input", "tap", str((left + right) // 2), str((top + bottom) // 2))

    def back(self):
        self.adb("shell", "input", "keyevent", "KEYCODE_BACK")

    def scroll(self):
        with Image.open(io.BytesIO(self.adb("exec-out", "screencap", "-p"))) as frame:
            width, height = frame.size
        self.adb("shell", "input", "swipe", str(width // 2), str(height * 4 // 5),
                 str(width // 2), str(height // 3), "350")

    def capture(self, folder, name, evidence):
        self.find(evidence)
        previous = None
        for _ in range(12):
            frame = self.adb("exec-out", "screencap", "-p")
            with Image.open(io.BytesIO(frame)) as image:
                # Ignore clocks and system indicators in the status/navigation bars.
                body = image.crop((0, image.height // 18, image.width, image.height * 19 // 20))
                signature = body.tobytes()
            if signature == previous:
                (folder / f"{name}.png").write_bytes(frame)
                return
            previous = signature
            time.sleep(.24)
        raise RuntimeError(f"{name} did not visually settle")


def capture_device(folder, failures):
    device = Device()
    device.adb("shell", "am", "start", "-W", "-a", "android.intent.action.MAIN",
               "-c", "android.intent.category.LAUNCHER", "-n", f"{PACKAGE}/com.shenmareparas.pathwise.MainActivity")
    home = r"^Pathwise(?:\n|$)"
    def return_home():
        for _ in range(5):
            try:
                device.find(home)
                return
            except LookupError:
                device.back()
                time.sleep(.3)
        device.find(home)

    return_home()
    device.capture(folder, "home", home)
    flows = [
        ("journey", r"^Journey\.", r"^Recenter on current level$"),
        ("daily-streak", r"^Daily streak", r"^Daily streak$"),
        ("time-attack", r"^Time Attack\..*Start$", r"^Time Attack$"),
        ("research", r"^Research\.", r"research ranks completed$"),
        ("boosts", r"^Boosts\.", r"^Boost inventory"),
        ("fortune-wheel", r"^Fortune Wheel,", r"^Fortune Wheel prizes$"),
        ("achievements", r"^Achievements\.", r"^Achievements$"),
        ("developer-dashboard", r"^Developer dashboard$", r"^Build mode: Debug$"),
        ("settings", r"^Settings$", r"^Audio & feedback"),
        ("themes", r"^Store\.", r"^Store$"),
    ]
    for name, entry, evidence in flows:
        try:
            device.tap(entry)
            device.capture(folder, name, evidence)
            if name == "themes":
                for label in ("Path tips", "Coins", "Premium"):
                    device.tap(f"^{label}$")
                    device.capture(folder, f"store-{label.lower().replace(' ', '-')}", r"^Store$")
            if name == "settings":
                device.capture(folder, "notification-settings", r"^Reminders")
                try:
                    device.tap(r"^Preferred reminder time")
                    device.capture(folder, "notification-time-picker", r"Cancel")
                    device.back()
                except LookupError as error:
                    failures["notification-time-picker"] = str(error)
                for _ in range(4):
                    try:
                        device.find(r"How to play")
                        device.tap(r"How to play")
                        device.capture(folder, "how-to-play", r"Draw one continuous route")
                        break
                    except LookupError:
                        device.scroll()
                else:
                    failures["how-to-play"] = "Tutorial entry was outside the Settings viewport."
        except (LookupError, RuntimeError, subprocess.SubprocessError) as error:
            failures[name] = str(error)
        finally:
            return_home()


def sheets(output, groups):
    font_path = Path("/System/Library/Fonts/Supplemental/Arial.ttf")
    font = ImageFont.truetype(str(font_path), 22)
    for source, paths in groups.items():
        for offset in range(0, len(paths), 12):
            group = paths[offset:offset + 12]
            with_frames = []
            for path in group:
                with Image.open(path) as original:
                    height = round(original.height * WIDTH / original.width)
                    frame = original.convert("RGB").resize(
                        (WIDTH, height), Image.Resampling.LANCZOS
                    )
                with_frames.append((frame, path.stem.replace("-", " ")))
            row_height = max(frame.height for frame, _ in with_frames) + 54
            sheet = Image.new("RGB", (4 * WIDTH, 3 * row_height), "#181b20")
            draw = ImageDraw.Draw(sheet)
            for index, (frame, label) in enumerate(with_frames):
                col, row = index % 4, index // 4
                x, y = col * WIDTH, row * row_height
                sheet.paste(frame, (x, y))
                lines = [""]
                for word in label.split():
                    candidate = f"{lines[-1]} {word}".strip()
                    if lines[-1] and draw.textlength(candidate, font=font) > WIDTH - 20:
                        lines.append(word)
                    else:
                        lines[-1] = candidate
                draw.multiline_text((x + WIDTH // 2, y + row_height - 28),
                                    "\n".join(lines), fill="white", font=font,
                                    anchor="mm", align="center", spacing=2)
            sheet.save(output / f"contact-{source}-{1 + offset // 12:02}.png")


def main():
    output = Path.home() / "Desktop/Pathwise-Screenshots" / datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    device_dir = output / "Pixel_8"
    fixture_dir = output / "Flutter"
    for folder in (device_dir, fixture_dir):
        folder.mkdir(parents=True)
    failures = {}
    try:
        capture_device(device_dir, failures)
    except (LookupError, RuntimeError, subprocess.SubprocessError) as error:
        failures["Pixel_8 navigation"] = str(error)
    try:
        with (output / "flutter.log").open("w") as log:
            result = subprocess.run(
                ["flutter", "test", "--no-pub", "test/widgets/ui_captures_test.dart",
                 "--reporter", "expanded", "--name",
                 "every screen renders cleanly on the light theme|"
                 "round results, streak protection and cloud recovery render|"
                 "screenshot-only states"],
                cwd=ROOT, env={**os.environ, "PATHWISE_CAPTURE_DIR": str(fixture_dir)},
                stdout=log, stderr=subprocess.STDOUT, timeout=240, check=False,
            )
        if result.returncode:
            failures["Flutter fixture run"] = "See flutter.log for the failing scenario."
    except (OSError, subprocess.TimeoutExpired) as error:
        failures["Flutter fixture run"] = str(error)
    required_fixtures = (
        "light-home", "light-journey", "light-puzzle", "initial-tutorial",
        "mechanic-walls", "mechanic-ice", "mechanic-gate", "mechanic-portal",
        "light-level-completion", "daily-gameplay", "daily-completion",
        "active-streak", "streak-recovery", "time-attack-gameplay",
        "time-attack-results", "light-research", "light-boosts", "light-wheel",
        "light-achievements", "light-store-themes", "light-store-tips",
        "light-store-upgrades", "light-settings", "developer-dashboard",
        "debug-premium-entitlements", "light-chapter-treasure",
        "premium-purchase-details",
    )
    for name in required_fixtures:
        if not (fixture_dir / f"{name}.png").is_file():
            failures[f"Flutter/{name}"] = "Expected screenshot was not generated."
    for name in ("notification-settings", "time-attack"):
        if not (device_dir / f"{name}.png").is_file():
            failures[f"Pixel_8/{name}"] = "Screen was not captured on the device."
    device_paths = sorted(device_dir.glob("*.png"))
    fixture_paths = sorted(fixture_dir.glob("*.png"))
    paths = device_paths + fixture_paths
    if paths:
        sheets(output, {"Pixel_8": device_paths, "Flutter": fixture_paths})
    (output / "manifest.json").write_text(json.dumps({
        "screenshots": [str(path.relative_to(output)) for path in paths],
        "uncaptured": failures,
    }, indent=2) + "\n")
    print(f"{len(paths)} screenshots in {output}")
    for name, error in failures.items():
        print(f"Uncaptured: {name} — {error}")
    subprocess.run(["open", str(output)], check=False)


if __name__ == "__main__":
    main()
