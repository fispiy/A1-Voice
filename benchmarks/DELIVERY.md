# Local delivery timing

Use a clean release build with synthetic phrases. Set A1_LAB_TIMING only on the process being tested. Quit any other A1 process first. Never run the installed and developer builds side by side. The normal app does not export these records.

From the project root on a test Mac, with A1 already installed in Applications and permissions granted, run the following in Terminal. The file retains only lines beginning with A1LAB1. Use a new file for each configuration.

```sh
mkdir -p work
umask 077
trace=$(mktemp "$PWD/work/a1-delivery.XXXXXX")
A1_LAB_TIMING=1 "/Applications/A1 Voice.app/Contents/MacOS/A1Voice" 2>&1 | awk '/^A1LAB1,/{print; fflush()}' > "$trace"
# After quitting A1 normally
python3 benchmarks/scripts/delivery_report.py "$trace"
python3 -m unittest discover -s benchmarks/scripts -p 'test_delivery_report.py'
```

Check that the launch method preserves the expected microphone and Accessibility permissions. Verify one ready session and one completed trial before a longer run. Avoid changing permissions of unrelated apps to get a timing trace. Each line has a random trace ID, a fixed event name and elapsed integer milliseconds. Keep raw traces local. The parser emits aggregate counts and percentiles.

Measure core-only, optional cleanup cold, and optional cleanup warm separately. Start with 100 warm short phrases per configuration on an M1 with 16 GB, then repeat on a newer Mac. Alternate application order. Keep a separate count of key presses including ones that never reached the stop handler. Distinguish silence, cancellation, held text, rejected writes and unverified paste. The denominator in the report is releases, not all physical key presses. Manually check exactly one insertion in the intended field and a single Undo. Compare timing with lab mode off using Instruments to estimate logging overhead.

A timing starts when the app handles Stop and ends at a verified Accessibility write. It excludes the physical key event dispatch and rendering. Reviewed and edit durations include the human pause. Direct dictation only qualifies for the primary p95. An unverified paste has no measured successful endpoint. Report counts alongside every percentile. Never infer application-wide insertion success or a pass on the 1.0 gates from these partial observations.
