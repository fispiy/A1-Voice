#!/usr/bin/env python3
"""Create a synthetic macOS-voice smoke set; never treat it as native-speaker evidence."""

import argparse
import json
import subprocess
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--config", type=Path, default=Path("benchmarks/config/multilingual-smoke.json"))
    parser.add_argument("--output", type=Path, default=Path("work/multilingual-smoke"))
    args = parser.parse_args()
    cases = json.loads(args.config.read_text())
    audio = args.output / "audio"
    audio.mkdir(parents=True, exist_ok=True)
    manual, automatic = [], []
    for case in cases:
        code = case["language"]
        path = audio / f"{code}.aiff"
        subprocess.run(
            ["say", "-v", case["voice"], "-r", "155", "-o", str(path), case["text"]],
            check=True)
        base = {"id": f"synthetic_{code}", "audio": str(path.resolve()),
                "intended_text": case["text"], "domain": "synthetic_multilingual_smoke"}
        manual.append({**base, "language": code})
        automatic.append(base)
    for name, records in (("manual-manifest.jsonl", manual), ("auto-manifest.jsonl", automatic)):
        (args.output / name).write_text("".join(json.dumps(row, ensure_ascii=False) + "\n" for row in records))


if __name__ == "__main__":
    main()
