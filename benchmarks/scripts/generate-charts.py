#!/usr/bin/env python3
"""Generate dependency-free SVG benchmark figures from checked result data."""

import argparse
import html
import json
from pathlib import Path

INK = "#12213A"
MUTED = "#63708A"
GRID = "#DCE2EE"
BLUE = "#2E52FA"
PURPLE = "#8B45E7"
CORAL = "#FF6157"
GREEN = "#1B9A6C"


def svg_start(title, subtitle, width=1200, height=680):
    return [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}" role="img" aria-labelledby="title desc">',
            f'<title id="title">{html.escape(title)}</title>', f'<desc id="desc">{html.escape(subtitle)}</desc>',
            '<rect width="100%" height="100%" rx="28" fill="#F8FAFF"/>',
            f'<text x="72" y="82" font-family="-apple-system,BlinkMacSystemFont,Segoe UI,sans-serif" font-size="38" font-weight="700" fill="{INK}">{html.escape(title)}</text>',
            f'<text x="72" y="119" font-family="-apple-system,BlinkMacSystemFont,Segoe UI,sans-serif" font-size="18" fill="{MUTED}">{html.escape(subtitle)}</text>']


def text(x, y, value, size=18, color=INK, weight=400, anchor="start"):
    return f'<text x="{x}" y="{y}" text-anchor="{anchor}" font-family="-apple-system,BlinkMacSystemFont,Segoe UI,sans-serif" font-size="{size}" font-weight="{weight}" fill="{color}">{html.escape(str(value))}</text>'


def horizontal_bars(title, subtitle, rows, maximum, suffix, output, lower_is_better=False):
    parts = svg_start(title, subtitle)
    left, top, span, row_height = 390, 180, 710, 90
    for i, (label, value, color) in enumerate(rows):
        y = top + i * row_height
        parts += [text(left - 24, y + 28, label, anchor="end"),
                  f'<rect x="{left}" y="{y}" width="{span}" height="34" rx="17" fill="{GRID}" opacity=".65"/>',
                  f'<rect x="{left}" y="{y}" width="{max(2, span * value / maximum):.1f}" height="34" rx="17" fill="{color}"/>',
                  text(left + span + 18, y + 27, f"{value:.1f}{suffix}", 20, INK, 700)]
    if lower_is_better:
        parts.append(text(72, 630, "Lower is better · exact Levenshtein scoring · 151 public diagnostic clips", 16, MUTED))
    parts.append("</svg>")
    output.write_text("\n".join(parts) + "\n")


def impact_chart(summary, output):
    changes = summary["changes_vs_raw_by_character_edits"]["vedu"]
    routed = summary["evidence_gated_cleanup"]
    parts = svg_start("What full Vedu cleanup changed", "Per-clip character edits versus raw Parakeet · 151 clips")
    rows = [("Improved", changes["improved"], GREEN), ("Unchanged", changes["unchanged"], BLUE),
            ("Damaged", changes["damaged"], CORAL)]
    total, x, y, width = sum(v for _, v, _ in rows), 72, 210, 1056
    cursor = x
    for label, value, color in rows:
        segment = width * value / total
        parts.append(f'<rect x="{cursor:.1f}" y="{y}" width="{segment:.1f}" height="72" fill="{color}"/>')
        if segment > 80:
            parts.append(text(cursor + segment / 2, y + 45, f"{label} {value}", 18, "#FFFFFF", 700, "middle"))
        cursor += segment
    legend_x = 72
    for label, value, color in rows:
        parts += [f'<rect x="{legend_x}" y="310" width="16" height="16" rx="3" fill="{color}"/>',
                  text(legend_x + 25, 324, f"{label} {value}", 16, MUTED, 600)]
        legend_x += 180
    parts += [text(72, 370, "Evidence-gated app policy", 24, INK, 700),
              text(72, 414, f"Runs cleanup on {routed['model_calls']} clips; bypasses {routed['model_calls_avoided']}", 28, PURPLE, 700),
              text(72, 458, f"CER {routed['character_error_rate'] * 100:.2f}% · WER {routed['word_error_rate'] * 100:.2f}%", 20, INK),
              text(72, 535, "The default policy targets explicit correction cues or missing final punctuation.", 18, MUTED),
              text(72, 568, "It preserves most measured quality gain without paying model latency on clean speech.", 18, MUTED), "</svg>"]
    output.write_text("\n".join(parts) + "\n")


def cost_chart(config, output):
    rows = [(name, value, [GREEN, BLUE, PURPLE][i]) for i, (name, value) in enumerate(config["monthly_usd"].items())]
    horizontal_bars("Recurring individual cost", f"USD per month · annual-plan equivalent where noted · checked {config['as_of']}", rows, 15, "", output)


def external_chart(baselines, output):
    public = next(item for item in baselines["benchmarks"] if item["clips"] == 151)
    rows = [(row["system"], row["zero_edit_rate"] * 100, [BLUE, PURPLE][i]) for i, row in enumerate(public["results"])]
    horizontal_bars("External judged benchmark snapshot", "Voice Arena public-set figures reported by Speakmac; A1 has not been scored by this judge", rows, 100, "%", output)


def multilingual_chart(summary, output):
    total = summary["case_count"]
    parts = svg_start(
        "Synthetic multilingual smoke test",
        "22 installed macOS voices · wiring and script evidence, not native-speaker accuracy",
        height=760)
    cards = [
        ("Manual hint exact", summary["manual_exact_matches"], BLUE),
        ("Automatic exact", summary["automatic_exact_matches"], PURPLE),
        ("Text language ID", summary["automatic_text_language_detection_matches"], GREEN),
    ]
    for i, (label, value, color) in enumerate(cards):
        x = 72 + i * 354
        parts += [f'<rect x="{x}" y="170" width="324" height="150" rx="22" fill="#FFFFFF"/>',
                  text(x + 24, 213, label, 17, MUTED, 600),
                  text(x + 24, 275, f"{value}/{total}", 44, color, 700)]
    exact = [row["language"] for row in summary["cases"] if row["automatic_character_edits"] == 0]
    edits = [f'{row["language"]} ({row["automatic_character_edits"]})' for row in summary["cases"] if row["automatic_character_edits"]]
    detection_misses = [f'{row["language"]}→{row["automatic_detected_language"]}' for row in summary["cases"] if not row["automatic_detection_match"]]
    parts += [text(72, 390, "Exact automatic transcripts", 20, INK, 700),
              text(72, 428, " · ".join(exact), 20, GREEN, 600),
              text(72, 490, "Automatic transcripts with literal character edits", 20, INK, 700),
              text(72, 528, " · ".join(edits), 18, CORAL, 600),
              text(72, 590, "Post-ASR text language-ID misses", 20, INK, 700),
              text(72, 628, " · ".join(detection_misses), 18, PURPLE, 600),
              text(72, 699, "Estonian, Latvian and Maltese were not exercised because matching macOS voices were unavailable.", 16, MUTED),
              "</svg>"]
    output.write_text("\n".join(parts) + "\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--summary", type=Path, required=True)
    parser.add_argument("--baselines", type=Path, required=True)
    parser.add_argument("--presentation", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--multilingual", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    summary = json.loads(args.summary.read_text())
    baselines = json.loads(args.baselines.read_text())
    config = json.loads(args.presentation.read_text())
    stages = summary["stages"]
    quality = [("Raw Parakeet", stages["raw"]["word_error_rate"] * 100, MUTED),
               ("Vedu on every clip", stages["vedu"]["word_error_rate"] * 100, BLUE),
               ("Evidence-gated default", summary["evidence_gated_cleanup"]["word_error_rate"] * 100, PURPLE)]
    horizontal_bars("Pipeline word error rate", "A1 stages on the same 151 clips", quality, 25, "%", args.output / "pipeline-quality.svg", True)
    latency = summary["latency_ms"]
    latency_rows = [("Parakeet ASR median", latency["asr_ms"]["median"], BLUE),
                    ("Parakeet ASR p95", latency["asr_ms"]["p95"], PURPLE),
                    ("Vedu median", latency["vedu_ms"]["median"], CORAL),
                    ("Vedu p95", latency["vedu_ms"]["p95"], INK)]
    horizontal_bars("Measured stage latency", "Milliseconds per clip on this Mac; warm 151-clip run", latency_rows, 3000, " ms", args.output / "stage-latency.svg")
    impact_chart(summary, args.output / "cleanup-impact.svg")
    cost_chart(config, args.output / "cost-comparison.svg")
    external_chart(baselines, args.output / "external-benchmark-context.svg")
    if args.multilingual:
        multilingual_chart(json.loads(args.multilingual.read_text()), args.output / "multilingual-smoke.svg")


if __name__ == "__main__":
    main()
