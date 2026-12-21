#!/usr/bin/env python3
"""Compare an A1 score JSON from `a1-bench` with sourced public baselines."""

import json
import pathlib
import sys


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: compare-benchmarks.py a1-metrics.json", file=sys.stderr)
        return 2
    root = pathlib.Path(__file__).resolve().parent.parent
    metrics = json.loads(pathlib.Path(sys.argv[1]).read_text())
    baselines = json.loads((root / "benchmarks" / "competitor-baselines.json").read_text())
    public = next(item for item in baselines["benchmarks"] if item["clips"] == 151)
    score = metrics["exactMatchRate"]
    report = {
        "a1_exact_match_rate": score,
        "comparisons": [
            {
                "system": row["system"],
                "baseline_zero_edit_rate": row["zero_edit_rate"],
                "delta": score - row["zero_edit_rate"],
                "meets_point_estimate": score >= row["zero_edit_rate"],
            }
            for row in public["results"]
        ],
        "warning": "Literal exact match is a diagnostic, not judged Zero Edit Rate or a parity claim. Use paired clips and speaker-clustered intervals.",
    }
    print(json.dumps(report, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
