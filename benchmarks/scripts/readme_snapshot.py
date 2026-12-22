#!/usr/bin/env python3
"""Build the compact GitHub figure from checked result files. No network calls."""
from html import escape
from pathlib import Path
import argparse
import hashlib
import re
import json
import subprocess

ROOT = Path(__file__).resolve().parents[2]
SUMMARY = ROOT / 'benchmarks/results/a1-151-pipeline-summary.json'
DEST = ROOT / 'assets/benchmarks/dictation-snapshot'
INK, SLATE, BLUE = '#10121e', '#545a6b', '#2843ba'


def render(data):
    raw, full = (data['stages'][k] for k in ('raw', 'vedu'))
    gate, n = data['evidence_gated_cleanup'], data['case_count']
    rec = data['latency_ms']['asr_ms']
    calls = gate['model_calls']
    if not (0 < n < 10000 and 0 <= calls <= n and calls + gate['model_calls_avoided'] == n):
        raise ValueError('Unexpected clip/call count. Check run and review layout.')
    if any(not 0 <= stage['word_error_rate'] < 1 for stage in (raw, gate, full)):
        raise ValueError('Unexpected WER. Review chart scale and run inputs.')
    svg = ['<svg xmlns="http://www.w3.org/2000/svg" width="1080" height="628" '
           'viewBox="0 0 1080 628" font-family="Inter, sans-serif">',
           '<title>How cleanup changes word error rate</title>',
           f'<desc>Same {n} public clips. Selective results are a replay.</desc>',
           '<defs><linearGradient id="voice"><stop stop-color="#778aff"/>'
           '<stop offset=".55" stop-color="#bb7aff"/><stop offset="1" stop-color="#ff7a80"/>'
           '</linearGradient></defs>']

    def box(x,y,w,h,c,r=0):
        svg.append(f'<rect x="{x}" y="{y}" width="{w:.2f}" height="{h}" rx="{r}" fill="{c}"/>')

    def label(x,y,t,size,weight=500,c=INK,anchor='start'):
        svg.append(f'<text x="{x}" y="{y}" font-size="{size}" font-weight="{weight}" '
                   f'fill="{c}" text-anchor="{anchor}">{escape(str(t))}</text>')

    box(0,0,1080,628,INK,30)
    svg.append('<path d="M1 170H1079V598Q1079 627 1050 627H30Q1 627 1 598Z" fill="#f8f9fc"/>')
    label(46,55,f'A1 VOICE    /    {n:,} ENGLISH CLIPS',23,620,'#bfc6e0')
    label(44,121,'What does cleanup change?',46,670,'white')
    # Decorative brand mark, intentionally outside the quantitative plot.
    heights=[6,14,30,48,23,9,18,42,84,58,31,16,25,59,97,71,30,15,8,25,54,32,12,6]
    path=' '.join(f'M{775+i*11} {85-v/2}v{v}' for i,v in enumerate(heights))
    svg.append(f'<path d="{path}" stroke="url(#voice)" stroke-width="5" stroke-linecap="round"/>')
    label(46,225,'Cleanup mode',25,560,SLATE)
    label(411,225,'Model calls',25,560,SLATE)
    label(1034,225,'Word error rate ↓',25,560,SLATE,'end')
    for i,(mode,count,stage) in enumerate([('Off',0,raw),('Selective replay',calls,gate),
                                            ('Every clip',n,full)]):
        y=296+i*86
        if i==1:
            box(25,y-49,1030,77,'#e8ecff',13)
        fg=BLUE if i==1 else INK
        label(46,y,mode,32,620,fg)
        box(411,y-20,242,17,'#d5dbe8',4)
        if count:
            box(411,y-20,242*count/n,17,BLUE if i==1 else '#565d76',4)
        label(754,y,f'{count:,}',31,600,fg,'end')
        label(1034,y,f"{stage['word_error_rate']:.2%}",35,660,fg,'end')
    box(46,510,988,2,'#dde0ea')
    label(46,555,'Speech recognition',26,620)
    label(1034,555,f"{rec['median']:,.0f} ms median    /    {rec['p95']:,.0f} ms p95",26,610,INK,'end')
    label(46,596,'Measured after warm-up. These times exclude cleanup and text insertion.',23,450,SLATE)
    return '\n'.join(svg+['</svg>'])+'\n'


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    svg = render(json.loads(SUMMARY.read_text()))
    source, png = DEST.with_suffix('.svg'), DEST.with_suffix('.png')
    stamp = DEST.with_suffix('.sha256')

    def manifest():
        files = [SUMMARY, source, png]
        return ''.join(f'{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.relative_to(ROOT)}\n'
                       for p in files)

    if args.check:
        for page in ('README.md', 'BENCHMARKS.md', 'docs/INSTALL.md'):
            file = ROOT / page
            for dest in re.findall(r'\]\(([^)]+)\)', file.read_text()):
                if dest.startswith(('https://','http://','#')):
                    continue
                if not (file.parent / dest.split('#')[0]).is_file():
                    raise SystemExit(f'Missing local link in {page}: {dest}')
        if manifest() != stamp.read_text():
            raise SystemExit('Snapshot inputs or image changed. Run make snapshot and review the diff.')
        if source.read_text() != svg:
            raise SystemExit('Stale README figure. Run make snapshot and review the caption.')
        if not png.read_bytes().startswith(b'\x89PNG\r\n\x1a\n'):
            raise SystemExit('Missing README PNG')
        return
    if 'Inter' not in subprocess.check_output(['fc-match','Inter','-f','%{family}'], text=True):
        raise SystemExit('Install the Inter typeface')
    source.write_text(svg)
    subprocess.run(['inkscape',str(source),'--export-width=2160','--export-filename='+str(png)],check=True)
    stamp.write_text(manifest())


if __name__ == '__main__':
    main()
