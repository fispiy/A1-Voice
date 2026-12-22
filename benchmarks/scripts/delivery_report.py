#!/usr/bin/env python3
"""Summarize only A1LAB1 records. Never write source lines or session identifiers."""
import argparse
import json
import math
import re
import sys
from collections import Counter, defaultdict

EVENTS = set("""shortcut_down recording_ready editing_selection release file_closed asr_complete
cleanup_entered cleanup_skipped cleanup_complete confirmation_wait target_validation_started
ax_write_attempted paste_attempted ax_write_verified paste_unverified draft_presented
cancelled failed no_speech""".split())
SESSION = re.compile(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}')


def read_events(lines):
    sessions = defaultdict(dict)
    for index, line in enumerate(lines, 1):
        if not line.startswith('A1LAB1,'):
            continue
        parts = line.rstrip('\r\n').split(',')
        if (len(parts) != 4 or not SESSION.fullmatch(parts[1]) or parts[2] not in EVENTS
                or not re.fullmatch(r'[0-9]{1,12}', parts[3])):
            raise ValueError(f'Malformed timing record on line {index}')
        _, session, key, value = parts
        times = sessions[session]
        if key in times or int(value) < max(times.values(), default=0):
            raise ValueError(f'Duplicate or decreasing timing on line {index}')
        times[key] = int(value)
    if not sessions:
        raise ValueError('No A1LAB1 timings found')
    return sessions.values()


def describe(values):
    if not values:
        return {'n': 0, 'median_ms': None, 'p95_ms': None}
    ordered = sorted(values)

    def percentile(p):
        x = (len(ordered) - 1) * p
        low, high = math.floor(x), math.ceil(x)
        return round(ordered[low] + (x-low)*(ordered[high]-ordered[low]), 2)

    return {'n': len(values), 'median_ms': percentile(.5), 'p95_ms': percentile(.95)}


def outcome(t):
    if 'ax_write_verified' in t:
        required = ['shortcut_down', 'recording_ready', 'release', 'file_closed', 'asr_complete',
                    'target_validation_started', 'ax_write_attempted', 'ax_write_verified']
        if ('paste_attempted' in t or 'paste_unverified' in t
                or any(key in t for key in ('failed', 'no_speech', 'draft_presented'))
                or [k for k in t if k in required] != required):
            raise ValueError('Ambiguous verified write')
        return 'verified'
    if 'paste_unverified' in t:
        if 'paste_attempted' not in t:
            raise ValueError('Paste outcome without a paste attempt')
        return 'unverified_paste'
    for key in ('draft_presented', 'failed', 'cancelled', 'no_speech'):
        if key in t:
            return key
    return 'incomplete'


def report(lines):
    counts = defaultdict(Counter)
    durations = defaultdict(list)
    for times in read_events(lines):
        if 'release' not in times:
            counts['no_release']['traces'] += 1
            continue
        group = ('edit' if 'editing_selection' in times else
                 'reviewed_dictation' if 'confirmation_wait' in times else 'direct_dictation')
        result = outcome(times)
        counts[group]['released'] += 1
        counts[group][result] += 1
        if result == 'verified':
            durations[group].append(times['ax_write_verified'] - times['release'])
    return {
        'counts': {k: dict(v) for k, v in counts.items()},
        'release_to_verified_ms': {key: describe(durations[key]) for key in
                                   ('direct_dictation', 'reviewed_dictation', 'edit')},
        'scope': 'Verified AX writes only. Review and edit durations include user time. '
                 'The release event is the app stop handler. No physical key-up or screen render is observed.'
    }


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('file', nargs='?', type=argparse.FileType('r'), default=sys.stdin)
    args = parser.parse_args()
    try:
        print(json.dumps(report(args.file), indent=2, sort_keys=True))
    except ValueError as exc:
        parser.error(str(exc))
