#!/usr/bin/env python3
"""Render publication graphics from the pinned A1 snapshots, using Inkscape and Inter."""
import argparse
import json
import subprocess
import tempfile
from html import escape
from pathlib import Path

parser = argparse.ArgumentParser()
for key in ('summary', 'baselines', 'presentation', 'multilingual', 'output'):
    parser.add_argument('--' + key, required=True, type=Path)
args = parser.parse_args()
data, board, plans, langs = [json.loads(path.read_text()) for path in
                             [args.summary, args.baselines, args.presentation, args.multilingual]]
out = args.output
out.mkdir(parents=True, exist_ok=True)
ink, gray, blue, pale, green, red = '#101c31', '#495c73', '#264fe0', '#e8eef8', '#007756', '#ae3928'
n = data['case_count']
raw, full = [data['stages'][k] for k in ('raw', 'vedu')]
gate = data['evidence_gated_cleanup']
change = data['changes_vs_raw_by_character_edits']['vedu']
bench = board['benchmarks'][0]
if (sum(change.values()) != n or gate['model_calls'] + gate['model_calls_avoided'] != n
        or bench['public_clips'] + bench['private_clips'] != bench['clips']
        or len(langs['cases']) != langs['case_count']):
    raise ValueError('Inconsistent snapshot counts')
if 'Inter' not in subprocess.check_output(['fc-match', 'Inter', '-f', '%{family}'], text=True):
    raise SystemExit('Install the Inter typeface first')

start = ('<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
         'viewBox="0 0 1080 {h}" width="1080" height="{h}" font-family="Inter, sans-serif">')
parts = []


def rect(x, y, w, h, fill, r=0):
    parts.append(f'<rect x="{x}" y="{y}" width="{w:.3f}" height="{h}" rx="{r}" fill="{fill}"/>')


def text(x, y, value, size=26, weight=500, color=ink, align='start'):
    parts.append(f'<text x="{x}" y="{y}" font-size="{size}" font-weight="{weight}" '
                 f'fill="{color}" text-anchor="{align}">{escape(str(value))}</text>')


def heading(label, title, subtitle, h):
    parts.clear()
    parts.append(start.format(h=h))
    parts.append(f'<title>{escape(title)}</title><desc>{escape(subtitle)}</desc>')
    rect(0, 0, 1080, h, '#f7f9fc')
    text(42, 50, label, 21, 700, blue)
    text(42, 108, title, 42, 700)
    text(42, 151, subtitle, 24, 450, gray)
    rect(42, 179, 996, 2, '#dae2ee')


def export(name):
    path = out / (name + '.svg')
    path.write_text('\n'.join(parts + ['</svg>']) + '\n')
    render(path, out / (name + '.png'))


def render(source, dest):
    subprocess.run(['inkscape', str(source), '--export-width=2160',
                    '--export-filename=' + str(dest.resolve())], check=True)


def bar(y, label, fraction, value, color=blue):
    if not 0 <= fraction <= 1:
        raise ValueError(label)
    text(42, y, label, 26, 600)
    rect(402, y-21, 458, 21, pale, 4)
    rect(402, y-21, 458 * fraction, 21, color, 4)
    text(1038, y, value, 28, 650, ink, 'end')


def row(y, values, color=ink, size=26, weight=550):
    for x, value, align in zip([42, 452, 748, 1038], values, ['start','middle','middle','end']):
        text(x, y, value, size, weight, color, align)


# The generated waveform is decorative. Render the wordmark as actual type.
art = Path(__file__).resolve().parents[2] / 'assets/a1-wave.png'
parts.append(start.format(h=361))
text(56, 148, 'A1 Voice', 85, 700, '#ffffff')
text(59, 213, 'Offline dictation for Mac', 36, 500, '#eef2ff')
text(60, 286, 'OPEN SOURCE    /    APPLE SILICON', 22, 600, '#b9cdff')
with tempfile.TemporaryDirectory() as temp:
    header = Path(temp) / 'header.svg'
    overlay = Path(temp) / 'header-text.png'
    header.write_text('\n'.join(parts + ['</svg>']))
    render(header, overlay)
    subprocess.run(['magick', str(art), '-resize', '2160x722!', str(overlay),
                    '-composite', '-strip', '-define', 'png:exclude-chunk=date,time',
                    str((out / 'a1-voice.png').resolve())], check=True)

heading('MAC DICTATION     /     ' + plans['as_of'], 'What can you do for free?',
        'Individual plans in USD. Pro rates are monthly equivalents with annual billing.', 516)
row(230, ['App', 'Free dictation', 'Offline on Mac', 'Pro / mo'], gray, 22, 600)
for i, p in enumerate(plans['products']):
    cost = plans['monthly_usd'][p['price_key']]
    row(294+i*64, [p['name'], p['free'], p['offline'], 'No fee' if cost == 0 else f'${cost}'],
        blue if i == 0 else ink, 27, 650 if i == 0 else 500)
text(42, 481, 'A1 is a developer alpha. Willow Mini is the fallback after the free Pro quota.', 23, 450, gray)
export('cost-comparison')

heading('VOICE ARENA     /     SELECTED APPS', 'How often was a draft ready to use?',
        f"Zero Edit Rate  ·  {bench['clips']} US English clips  ·  Majority vote of five AI judges", 473)
for i, result in enumerate(bench['results']):
    score = result['zero_edit_rate']
    bar(242+73*i, result['system'], score, f'{score:.2%}', '#526da9')
text(42, 389, 'A1 Voice', 26, 650, blue)
text(402, 389, 'No comparable score yet', 26, 600, blue)
text(42, 440, 'Bars run from 0 to 100%. A1 measures literal word errors separately.', 23, 450, gray)
export('external-benchmark-context')

diff = (raw['word_error_rate']-full['word_error_rate'])*100
heading('A1 VOICE     /     TRANSCRIPTION', f'Full cleanup cut word error by {diff:.2f} points',
        f'{n} public clips  ·  Lower word error rate (WER) is better  ·  Case and punctuation count', 514)
row(228, ['Mode', 'Model calls', 'Word edits', 'WER'], gray, 23)
for i,(label, calls, stage) in enumerate([('Raw speech',0,raw),('Selective¹',gate['model_calls'],gate),
                                        ('Full cleanup',n,full)]):
    row(292+i*63, [label, calls, f"{stage['word_edits']:,}", f"{stage['word_error_rate']:.2%}"],
        blue if i==1 else ink, 28)
text(42,480,'¹ Estimated by replaying the selection rule on the same clips after the run.',23,450,gray)
export('pipeline-quality')

heading('A1 VOICE     /     CLEANUP', f"{change['unchanged']} of {n} clips had the same error count",
        'Each square is one clip, grouped by change in character edits after full cleanup.', 500)
i = 0
for key, label, color, x, shade in [('improved','Fewer',green,42,green),('unchanged','Same',gray,394,'#c7d2e3'),
                                     ('damaged','More',red,750,red)]:
    text(x,238,f'{label}   {change[key]}',27,650,color)
    for _ in range(change[key]):
        rect(42+(i%38)*26.3,269+(i//38)*31,22,24,shade,4)
        i+=1
text(42,441,'Equal counts can include wording changes. The selective rule would skip',24,450,gray)
text(42,475,f"{gate['model_calls_avoided']} of {n} cleanup calls ({gate['model_calls_avoided']/n:.1%}). Actual time saved needs a live test.",24,450,gray)
export('cleanup-impact')

a, c = [data['latency_ms'][key] for key in ('asr_ms','vedu_ms')]
heading('A1 VOICE     /     LATENCY', 'Cleanup has the longest waits',
        f'Warm run  ·  {n} clips  ·  Each stage timed separately  ·  Shorter is faster', 535)
scale = max(a['p95'], c['p95'])
for i, (label, stage, key) in enumerate([('Speech · median',a,'median'),('Speech · 95th percentile',a,'p95'),
                                        ('Cleanup · median',c,'median'),('Cleanup · 95th percentile',c,'p95')]):
    ms = stage[key]
    bar(241+65*i,label,ms/scale,f'{ms:,.0f} ms',blue if i<2 else '#7250ba')
text(42,499,'These times exclude recording, checking the destination and inserting text.',23,450,gray)
export('stage-latency')

m=langs['case_count']
heading('A1 VOICE     /     LANGUAGE CHECK', f'{m} languages tested with synthetic speech',
        'One sentence per macOS voice. Human speakers and accents still need testing.',470)
for i,(label, key) in enumerate([('Manual · exact text','manual_exact_matches'),('Auto · exact text','automatic_exact_matches'),
                                 ('Auto · language ID','automatic_text_language_detection_matches')]):
    v=langs[key]
    bar(242+i*70,label,v/m,f'{v} / {m}')
text(42,435,'Language ID checks whether A1 recognized the language of the transcript.',23,450,gray)
export('multilingual-smoke')
