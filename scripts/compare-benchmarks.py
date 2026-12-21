#!/usr/bin/env python3
"""Present methodologically distinct A1 and external metrics without subtraction."""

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
    report = {
        "a1_same_run_exact_metrics": metrics,
        "external_judged_baselines": public,
        "comparable": False,
        "warning": "A1 literal exact-match/CER/WER and externally reported judged Zero Edit Rate are different estimands. No delta, ranking, or parity claim is calculated. Use paired outputs on the same scored manifest with the same judge protocol.",
    }
    print(json.dumps(report, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
