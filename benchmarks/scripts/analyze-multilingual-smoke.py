#!/usr/bin/env python3
"""Summarize synthetic multilingual smoke outputs with explicit evidence limits."""

import argparse
import json
from pathlib import Path


def distance(left, right):
    prior = list(range(len(right) + 1))
    for index, a in enumerate(left, 1):
        current = [index]
        for offset, b in enumerate(right, 1):
            current.append(min(current[-1] + 1, prior[offset] + 1,
                               prior[offset - 1] + (a != b)))
        prior = current
    return prior[-1]


def load(path):
    return [json.loads(line) for line in path.read_text().splitlines() if line.strip()]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("manual", type=Path)
    parser.add_argument("automatic", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    manual, automatic = load(args.manual), load(args.automatic)
    if len(manual) != len(automatic) or {x["id"] for x in manual} != {x["id"] for x in automatic}:
        raise SystemExit("manual and automatic runs must contain identical IDs")
    auto_by_id = {x["id"]: x for x in automatic}
    rows = []
    for record in manual:
        auto = auto_by_id[record["id"]]
        reference = record["intended_text"]
        code = record["id"].removeprefix("synthetic_")
        rows.append({
            "language": code,
            "manual_prediction": record["raw_transcript"],
            "manual_character_edits": distance(record["raw_transcript"], reference),
            "automatic_prediction": auto["raw_transcript"],
            "automatic_character_edits": distance(auto["raw_transcript"], reference),
            "automatic_detected_language": auto.get("detected_language"),
            "automatic_language_confidence": auto.get("language_confidence"),
            "automatic_detection_match": auto.get("detected_language") == code,
            "manual_asr_ms": record["asr_ms"],
            "automatic_asr_ms": auto["asr_ms"],
        })
    summary = {
        "schema_version": 1,
        "case_count": len(rows),
        "manual_exact_matches": sum(row["manual_character_edits"] == 0 for row in rows),
        "automatic_exact_matches": sum(row["automatic_character_edits"] == 0 for row in rows),
        "automatic_text_language_detection_matches": sum(row["automatic_detection_match"] for row in rows),
        "cases": rows,
        "limitations": [
            "Synthetic macOS voices are a wiring and script-preservation smoke test, not native-speaker accuracy evidence.",
            "Automatic detected_language is NaturalLanguage classification of ASR output, not Parakeet audio-language telemetry.",
            "Three Parakeet languages lacked an installed matching macOS voice: Estonian, Latvian and Maltese."
        ]
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()
