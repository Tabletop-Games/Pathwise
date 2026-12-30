# /// script
# requires-python = ">=3.11"
# dependencies = ["modal==1.6.4"]
# ///
"""Assemble certified Modal shards into the next unsigned production export."""

import argparse
import gzip
import os
import shutil
import subprocess
import tempfile
import zipfile
from pathlib import Path


def assemble(fingerprint, first, count):
    import modal

    cache = modal.Dict.from_name("pathwise-certified-shards")
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp)
        shutil.copytree("/inputs", work, dirs_exist_ok=True)
        for pack in range(first, first + count):
            header = None
            with (work / f"pack-{pack}.jsonl").open("wb") as out:
                for offset in range(0, 10000, 2000):
                    start = (pack - 1) * 10000 + 1 + offset
                    engine, rows = gzip.decompress(cache[fingerprint, start]).split(
                        b"\n", 1
                    )
                    if header is None:
                        header = engine
                        out.write(header + b"\n")
                    if header != engine:
                        raise ValueError("Mixed engine versions")
                    out.write(rows)
        log = subprocess.check_output(["/merge", str(first), str(count)], cwd=work)
        print(log.decode(), flush=True)
        result = work / "result.zip"
        with zipfile.ZipFile(result, "w", zipfile.ZIP_DEFLATED) as z:
            z.writestr("verification.txt", log)
            for folder in ("unsigned", "run"):
                for file in (work / folder).iterdir():
                    if file.is_file():
                        z.write(file, file.relative_to(work))
        return result.read_bytes()


def main():
    import modal
    from search import base_image, stage

    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("previous", "ledger", "out"):
        parser.add_argument("--" + name, type=Path, required=True)
    parser.add_argument("--first-pack", type=int, required=True)
    parser.add_argument("--packs", type=int, choices=range(1, 11), required=True)
    args = parser.parse_args()
    if args.out.exists():
        parser.error("Choose a new output filename")
    if args.first_pack < 2 or args.first_pack + args.packs > 1001:
        parser.error("Expected packs 2–1000")
    app = modal.App("pathwise-assemble")
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        src = root / "src"
        key = stage(src)
        for pattern in (
            "tool/catalogue/source_hash.dart",
            "lib/catalogue/*.dart",
            "tool/catalogue/production/*.dart",
            "tool/modal/merge.dart",
            "tool/modal/search_cache.dart",
        ):
            for path in Path().glob(pattern):
                shutil.copyfile(path, src / path)
        shutil.copyfile("assets/catalogue/config.json", src / "config.json")
        with (src / "pubspec.yaml").open("a") as f:
            f.write("dependencies:\n  crypto: 3.0.8\n")
        data = root / "inputs"
        (data / "run").mkdir(parents=True)
        (data / "unsigned").mkdir()
        for name in ("accepted.bin", "production.json"):
            shutil.copyfile(args.ledger / name, data / "run" / name)
        shutil.copyfile(
            args.previous / "manifest.json", data / "unsigned/manifest.json"
        )
        shutil.copyfile(args.previous / "manifest.sig", data / "previous.sig")
        rev = subprocess.check_output(
            ["git", "rev-parse", "--short=12", "HEAD"], text=True
        ).strip()
        image = (
            base_image(modal)
            .add_local_dir(src, "/src", copy=True)
            .run_commands(
                f"cd /src && /opt/dart-sdk/bin/dart pub get && HASH=$(/opt/dart-sdk/bin/dart run tool/catalogue/source_hash.dart) && /opt/dart-sdk/bin/dart compile exe tool/modal/merge.dart -o /merge -DENGINE_REV={rev} -DENGINE_HASH=$HASH"
            )
            .add_local_dir(data, "/inputs")
        )
        # Modal returns large archives through its blob store, which requires egress.
        worker = app.function(image=image, cpu=4, memory=4096, timeout=3600)(assemble)
        with modal.enable_output(), app.run():
            payload = worker.remote(key, args.first_pack, args.packs)
        args.out.parent.mkdir(parents=True, exist_ok=True)
        with args.out.open("xb") as output:
            output.write(payload)


if __name__ == "__main__":
    os.chdir(Path(__file__).resolve().parents[2])
    main()
