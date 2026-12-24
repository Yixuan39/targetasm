#!/usr/bin/env python3
"""Merge Compleasm/BUSCO and QUAST reports into stage traces or multi-assembly QC tables."""

import csv
import re
import sys
from pathlib import Path

STEPS = {
    'metamdbg': 'metaMDBG',
    'fcs_initial': 'fcs_gx round 1',
    'hifiasm': 'hifiasm',
    'fcs_final': 'fcs_gx round 2',
}

BUSCO_RE = re.compile(
    r'C:\s*([0-9.]+)%\[S:\s*([0-9.]+)%,\s*D:\s*([0-9.]+)%\],\s*F:\s*([0-9.]+)%,\s*M:\s*([0-9.]+)%,\s*n:\s*([0-9]+)'
)


def write_rows(path: str, rows: list[dict], delimiter: str = ',') -> None:
    with Path(path).open('w', newline='') as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0]), delimiter=delimiter, lineterminator='\n')
        w.writeheader()
        w.writerows(rows)


def parse_ortho(tool: str, path: Path) -> dict[str, str]:
    text = path.read_text()
    if tool == 'busco':
        c, s, d, f, m, n = BUSCO_RE.search(text).groups()
        return {'C': f'{c}%', 'S': f'{s}%', 'D': f'{d}%', 'F': f'{f}%', 'M': f'{m}%', 'N': n}
    vals = {
        m.group(1): m.group(2).split(',', 1)[0].strip()
        for line in text.splitlines()
        if (m := re.fullmatch(r'\s*([SDFIMN]):\s*(.+)', line))
    }
    return {'C': f"{float(vals['S'].rstrip('%')) + float(vals['D'].rstrip('%')):.2f}%", **vals}


def parse_quast(path: Path) -> dict[str, str]:
    with path.open(newline='') as f:
        return {r[0]: r[1] for r in list(csv.reader(f, delimiter='\t'))[1:] if len(r) == 2}


def merge_sample_stages(tool: str, sample_id: str, prefix: str) -> None:
    ext = 'busco_summary.txt' if tool == 'busco' else 'compleasm_summary.txt'
    trace = [
        {'Step': label, **parse_ortho(tool, Path(f'{sample_id}.{st}.{ext}')), **parse_quast(Path(f'{sample_id}.{st}.quast_report.tsv'))}
        for st, label in STEPS.items()
    ]
    write_rows(f'{prefix}.quality_trace.csv', trace)
    final = {'file': f'{sample_id}.fasta.gz', **{k: v for k, v in trace[-1].items() if k != 'Step'}}
    write_rows(f'{prefix}.quality_final.csv', [final])


def merge_qc_table(tool: str, out_tsv: str) -> None:
    ext = f".{'busco' if tool == 'busco' else 'compleasm'}_summary.txt"
    samples = sorted(p.name.removesuffix(ext) for p in Path('.').glob(f'*{ext}'))
    rows = [
        {'file': s, **parse_ortho(tool, Path(f'{s}{ext}')), **parse_quast(Path(f'{s}.quast_report.tsv'))}
        for s in samples
    ]
    write_rows(out_tsv, rows, delimiter='\t')


if __name__ == '__main__':
    if sys.argv[1] == 'merge':
        merge_sample_stages(sys.argv[2], sys.argv[3], sys.argv[4])
    elif sys.argv[1] == 'table':
        merge_qc_table(sys.argv[2], sys.argv[3])
