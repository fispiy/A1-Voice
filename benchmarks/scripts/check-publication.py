#!/usr/bin/env python3
"""Check aggregate evidence against public numeric records without private predictions."""
import csv
import json
from collections import Counter
from pathlib import Path
from statistics import median, quantiles

root = Path(__file__).resolve().parents[1] / 'results'
data = json.loads((root / 'a1-151-pipeline-summary.json').read_text())
multi = json.loads((root / 'a1-multilingual-synthetic-smoke.json').read_text())
with (root / 'a1-151-case-deltas.csv').open(newline='') as file:
    rows = list(csv.DictReader(file))


def check(actual, expected, key):
    if actual != expected:
        raise SystemExit(f'{key} mismatch | {actual} vs {expected}')


check(len(rows), data['case_count'], 'row count')
check(len({r['id'] for r in rows if r['id']}), len(rows), 'unique IDs')
check(dict(Counter(r['cleanup_decision'] for r in rows)), data['cleanup_decisions'], 'decisions')
for stage in ('raw', 'basic', 'vedu'):
    check(sum(int(r[stage+'_char_edits']) for r in rows), data['stages'][stage]['character_edits'], stage)
    if stage != 'raw':
        changes = Counter()
        for row in rows:
            delta = int(row[stage+'_char_edits']) - int(row['raw_char_edits'])
            check(delta, int(row[stage+'_delta_vs_raw']), row['id'])
            changes['damaged' if delta > 0 else 'improved' if delta < 0 else 'unchanged'] += 1
        for key in ('improved', 'damaged', 'unchanged'):
            check(changes[key], data['changes_vs_raw_by_character_edits'][stage][key], key)
for stage, stats in data['latency_ms'].items():
    times = [int(r[stage]) for r in rows]
    check(median(times), stats['median'], stage)
    check(round(quantiles(times, n=20, method='inclusive')[-1], 1), stats['p95'], stage)
    print(stage, 'total ms', sum(times))
check(len(multi['cases']), multi['case_count'], 'synthetic count')
for mode in ('automatic', 'manual'):
    check(sum(c[mode+'_character_edits'] == 0 for c in multi['cases']), multi[mode+'_exact_matches'], mode)
check(sum(c['automatic_detection_match'] for c in multi['cases']),
      multi['automatic_text_language_detection_matches'], 'language ID')
print('Published numeric checks passed. Per-clip WER and routing need private predictions.')
