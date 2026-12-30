# /// script
# requires-python = ">=3.11"
# dependencies = ["modal==1.6.4"]
# ///
"""Search independent pack ranges on Modal. Only generator sources leave this machine."""

import argparse
import gzip
import hashlib
import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path


def stage(root):
    files = [
        Path("tool/modal/search.dart"),
        Path("tool/catalogue/identity.dart"),
        Path("tool/catalogue/production/candidate.dart"),
        Path("tool/catalogue/production/pool.dart"),
        Path("lib/catalogue/bytes.dart"),
        Path("lib/catalogue/record.dart"),
    ]
    files.extend(Path("lib/logic/engine").glob("*.dart"))
    files.extend(
        Path(f"lib/logic/{name}.dart")
        for name in (
            "game_controller",
            "puzzle",
            "puzzle_random",
            "puzzle_solver",
            "puzzle_profile",
            "puzzle_generator",
        )
    )
    digest = hashlib.sha256()
    for path in sorted(files):
        (root / path).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(path, root / path)
        digest.update(str(path).encode() + b"\0" + (root / path).read_bytes())
    (root / "pubspec.yaml").write_text("name: pathwise\nenvironment:\n  sdk: ^3.14.0\n")
    return digest.hexdigest()


def solve(task):
    import modal

    fingerprint, first = task
    cache = modal.Dict.from_name("pathwise-certified-shards")
    key = (fingerprint, first)
    if key in cache:
        return first, "cached"
    pack = (first - 1) // 10000 + 1
    prefix = Path(f"/prefix/{pack:06}.jsonl")
    args = ["/search", str(first), "2000", "8"]
    if prefix.exists():
        args.append(str(prefix))
    data = subprocess.check_output(args, cwd="/src")
    lines = data.splitlines()
    if len(lines) != 2001 or {json.loads(x)[0] for x in lines[1:]} != set(
        range(first, first + 2000)
    ):
        raise ValueError(f"Incomplete shard {first}")
    cache[key] = gzip.compress(data, compresslevel=1)
    return first, "certified"


def base_image(modal):
    return (
        modal.Image.debian_slim(python_version="3.12")
        .apt_install("curl", "unzip")
        .run_commands(
            "curl -fsSL --retry 3 https://storage.googleapis.com/dart-archive/channels/stable/release/3.14.0/sdk/dartsdk-linux-x64-release.zip -o /tmp/sdk.zip && unzip -q /tmp/sdk.zip -d /opt && rm /tmp/sdk.zip"
        )
    )


def run(src, fingerprint, packs, prefix):
    import modal

    app = modal.App("pathwise-certify")
    modal.Dict.from_name("pathwise-certified-shards", create_if_missing=True).hydrate()
    image = (
        base_image(modal)
        .add_local_dir(src, "/src", copy=True)
        .run_commands(
            "cd /src && /opt/dart-sdk/bin/dart pub get --offline && /opt/dart-sdk/bin/dart compile exe tool/modal/search.dart -o /search"
        )
    )
    if prefix:
        image = image.add_local_dir(
            prefix, "/prefix", ignore=lambda p: not str(p).endswith(".jsonl")
        )
    worker = app.function(
        image=image,
        cpu=8,
        memory=2048,
        timeout=3600,
        max_containers=50,
        retries=1,
        block_network=True,
    )(solve)
    tasks = [
        (fingerprint, (pack - 1) * 10000 + 1 + offset)
        for pack in packs
        for offset in range(0, 10000, 2000)
    ]
    with modal.enable_output(), app.run():
        for n, (start, status) in enumerate(worker.map(tasks, order_outputs=False), 1):
            print(f"{n}/{len(tasks)}: {start}-{start + 1999} {status}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--first-pack", type=int, required=True)
    parser.add_argument("--packs", type=int, choices=range(1, 11), required=True)
    parser.add_argument("--prefix", type=Path)
    args = parser.parse_args()
    if args.first_pack < 1 or args.first_pack + args.packs > 1001:
        parser.error("Choose packs within 1–1000")
    os.chdir(Path(__file__).resolve().parents[2])
    with tempfile.TemporaryDirectory() as temp:
        root = Path(temp)
        key = stage(root)
        print(key, flush=True)
        run(
            root, key, range(args.first_pack, args.first_pack + args.packs), args.prefix
        )
