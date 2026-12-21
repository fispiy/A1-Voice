#!/usr/bin/env python3
"""Analyze immutable A1 stage predictions without publishing corpus text."""

import argparse
import csv
import json
import math
import statistics
from pathlib import Path


def distance(left, right):
    previous = list(range(len(right) + 1))
    for index, a in enumerate(left, 1):
        current = [index]
        for offset, b in enumerate(right, 1):
            current.append(min(current[-1] + 1, previous[offset] + 1,
                               previous[offset - 1] + (a != b)))
        previous = current
    return previous[-1]


def percentile(values, fraction):
    ordered = sorted(values)
    position = (len(ordered) - 1) * fraction
    low = math.floor(position)
    high = math.ceil(position)
    if low == high:
        return ordered[low]
    return ordered[low] + (ordered[high] - ordered[low]) * (position - low)


def route_cleanup(text):
    value = text.strip()
    lower = value.lower()
    cues = (", sorry,", " sorry,", ", i mean,", " i mean ", ", no,")
    return bool(value) and (any(cue in lower for cue in cues) or value[-1] not in ".!?…")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("predictions", type=Path)
    parser.add_argument("summary", type=Path)
    parser.add_argument("case_deltas", type=Path)
    args = parser.parse_args()

    records = [json.loads(line) for line in args.predictions.read_text().splitlines() if line.strip()]
    if not records or any(record.get("status") != "ok" for record in records):
        raise SystemExit("analysis requires a non-empty, all-success prediction file")

    stages = {"raw": "raw_transcript", "basic": "deterministic_prediction", "vedu": "prediction"}
    totals = {stage: {"chars": 0, "words": 0, "exact": 0} for stage in stages}
    reference_chars = reference_words = 0
    rows = []
    changes = {"basic": {"improved": 0, "damaged": 0, "unchanged": 0},
               "vedu": {"improved": 0, "damaged": 0, "unchanged": 0}}

    for record in records:
        reference = record["intended_text"]
        reference_chars += len(reference)
        reference_words += len(reference.split())
        errors = {}
        for stage, key in stages.items():
            prediction = record[key]
            char_errors = distance(prediction, reference)
            word_errors = distance(prediction.split(), reference.split())
            errors[stage] = (char_errors, word_errors)
            totals[stage]["chars"] += char_errors
            totals[stage]["words"] += word_errors
            totals[stage]["exact"] += prediction == reference
        row = {
            "id": record["id"], "domain": record.get("domain", ""),
            "cleanup_decision": record["cleanup_decision"],
            "raw_char_edits": errors["raw"][0], "basic_char_edits": errors["basic"][0],
            "vedu_char_edits": errors["vedu"][0],
            "basic_delta_vs_raw": errors["basic"][0] - errors["raw"][0],
            "vedu_delta_vs_raw": errors["vedu"][0] - errors["raw"][0],
            "vedu_delta_vs_basic": errors["vedu"][0] - errors["basic"][0],
            "asr_ms": record["asr_ms"], "deterministic_ms": record["deterministic_ms"],
            "vedu_ms": record["vedu_ms"],
        }
        rows.append(row)
        for stage in ("basic", "vedu"):
            delta = errors[stage][0] - errors["raw"][0]
            changes[stage]["improved" if delta < 0 else "damaged" if delta > 0 else "unchanged"] += 1

    timing = {}
    for field in ("asr_ms", "deterministic_ms", "vedu_ms"):
        values = [record[field] for record in records]
        timing[field] = {
            "median": round(statistics.median(values), 1),
            "p90": round(percentile(values, .9), 1),
            "p95": round(percentile(values, .95), 1),
            "max": max(values),
        }

    decision_counts = {}
    for record in records:
        decision_counts[record["cleanup_decision"]] = decision_counts.get(record["cleanup_decision"], 0) + 1

    routed = [record for record in records if route_cleanup(record["raw_transcript"])]
    routed_char_edits = sum(distance(
        record["prediction"] if route_cleanup(record["raw_transcript"]) else record["deterministic_prediction"],
        record["intended_text"]) for record in records)
    routed_word_edits = sum(distance(
        (record["prediction"] if route_cleanup(record["raw_transcript"]) else record["deterministic_prediction"]).split(),
        record["intended_text"].split()) for record in records)

    summary = {
        "schema_version": 1,
        "case_count": len(records),
        "stages": {
            stage: {
                "character_edits": values["chars"],
                "character_error_rate": values["chars"] / reference_chars,
                "word_edits": values["words"],
                "word_error_rate": values["words"] / reference_words,
                "exact_matches": values["exact"],
                "exact_match_rate": values["exact"] / len(records),
            } for stage, values in totals.items()
        },
        "changes_vs_raw_by_character_edits": changes,
        "cleanup_decisions": decision_counts,
        "evidence_gated_cleanup": {
            "model_calls": len(routed),
            "model_calls_avoided": len(records) - len(routed),
            "character_edits": routed_char_edits,
            "character_error_rate": routed_char_edits / reference_chars,
            "word_edits": routed_word_edits,
            "word_error_rate": routed_word_edits / reference_words,
            "total_model_time_ms": sum(record["vedu_ms"] for record in routed),
        },
        "latency_ms": timing,
        "notes": [
            "Metrics use exact Levenshtein distance with no case or punctuation normalization.",
            "Per-case output contains identifiers and numeric deltas, but no corpus or transcript text.",
            "Vedu time is cleanup inference only; ASR and cleanup execute sequentially in the application."
        ]
    }
    args.summary.parent.mkdir(parents=True, exist_ok=True)
    args.case_deltas.parent.mkdir(parents=True, exist_ok=True)
    args.summary.write_text(json.dumps(summary, indent=2) + "\n")
    with args.case_deltas.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)


if __name__ == "__main__":
    main()
