#!/usr/bin/env python3
"""Parse Compleasm/BUSCO and QUAST reports into stage traces or multi-assembly QC tables."""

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

BUSCO_ONELINE = re.compile(
    r'C:\s*([0-9.]+)%\[S:\s*([0-9.]+)%,\s*D:\s*([0-9.]+)%\],\s*F:\s*([0-9.]+)%,\s*M:\s*([0-9.]+)%,\s*n:\s*([0-9]+)'
)


def write_delimited(path: str, rows: list[dict], fields: list[str], delimiter: str = ',') -> None:
    with Path(path).open('w', newline='') as handle:
        writer = csv.DictWriter(handle, fieldnames=fields, delimiter=delimiter)
        writer.writeheader()
        writer.writerows(rows)


def parse_compleasm(summary_path: str) -> dict[str, str]:
    parsed: dict[str, str] = {}
    for line in Path(summary_path).read_text().splitlines():
        match = re.fullmatch(r'\s*([SDFIMN]):\s*(.+)', line)
        if match:
            key, value = match.groups()
            if key in parsed:
                raise ValueError(f'Duplicate Compleasm metric {key} in {summary_path}')
            parsed[key] = value.split(',', 1)[0].strip()
    if not all(k in parsed for k in 'SDFMN'):
        raise ValueError(f'Missing Compleasm S/D/F/M/N metrics in {summary_path}')
    return parsed


def parse_busco(summary_path: str) -> dict[str, str]:
    text = Path(summary_path).read_text()
    match = BUSCO_ONELINE.search(text)
    if not match:
        raise ValueError(f'Could not parse BUSCO one-line summary in {summary_path}')
    _c, s, d, f, m, n = match.groups()
    return {'S': f'{s}%', 'D': f'{d}%', 'F': f'{f}%', 'M': f'{m}%', 'N': n}


def parse_quast(quast_path: str) -> dict[str, str]:
    parsed: dict[str, str] = {}
    with Path(quast_path).open(newline='') as handle:
        reader = csv.reader(handle, delimiter='\t')
        header = next(reader, [])
        if len(header) != 2 or header[0] != 'Assembly':
            raise ValueError(f'Expected single-assembly QUAST report: {quast_path}')
        for fields in reader:
            if not fields:
                continue
            if len(fields) != 2 or fields[0] in parsed:
                raise ValueError(f'Invalid or duplicate QUAST metric in {quast_path}: {fields}')
            parsed[fields[0]] = fields[1]
    if 'N50' not in parsed:
        raise ValueError(f'Missing N50 in QUAST report: {quast_path}')
    return parsed


def collect_metrics(tool: str, stage: str, ortholog_path: str, quast_path: str, out_csv: str) -> None:
    if tool == 'compleasm':
        ortho = parse_compleasm(ortholog_path)
    elif tool == 'busco':
        ortho = parse_busco(ortholog_path)
    else:
        raise ValueError(f"Unsupported QC tool '{tool}' (expected 'compleasm' or 'busco')")
    quast = parse_quast(quast_path)
    overlap = set(ortho) & set(quast)
    if overlap:
        raise ValueError(f'Overlapping ortholog and QUAST keys: {overlap}')
    row = {'Step': stage, **ortho, **quast}
    write_delimited(out_csv, [row], list(row), delimiter=',')


def read_single_row_csv(path: str) -> dict[str, str]:
    with Path(path).open(newline='') as handle:
        rows = list(csv.DictReader(handle))
    if len(rows) != 1 or None in rows[0] or any(v is None for v in rows[0].values()):
        raise ValueError(f'Expected a single complete CSV row in {path}')
    return rows[0]


def merge_sample_stages(sample_id: str, files: list[str]) -> None:
    by_stage: dict[str, dict[str, str]] = {}
    for file in files:
        row = read_single_row_csv(file)
        stage = row.get('Step', '')
        if stage not in STEPS or stage in by_stage:
            raise ValueError(f'Unknown or duplicate stage in {file}: {stage}')
        by_stage[stage] = row
    if set(by_stage) != set(STEPS):
        raise ValueError(f'Missing assembly stages: {set(STEPS) - set(by_stage)}')

    fields = ['Step']
    for stage in STEPS:
        fields.extend(k for k in by_stage[stage] if k not in fields)

    trace_rows = [dict(by_stage[st], Step=label) for st, label in STEPS.items()]
    write_delimited(f'{sample_id}.quality_trace.csv', trace_rows, fields, delimiter=',')

    final_row = {'file': f'{sample_id}.fasta.gz', **{k: v for k, v in by_stage['fcs_final'].items() if k != 'Step'}}
    write_delimited(f'{sample_id}.quality_final.csv', [final_row], ['file'] + fields[1:], delimiter=',')


def merge_qc_table(out_tsv: str, files: list[str]) -> None:
    rows = []
    fields = ['file']
    for file in sorted(files):
        row = read_single_row_csv(file)
        sample = row.pop('Step')
        out_row = {'file': sample, **row}
        fields.extend(k for k in out_row if k not in fields)
        rows.append(out_row)
    rows.sort(key=lambda r: r['file'])
    write_delimited(out_tsv, rows, fields, delimiter='\t')


if __name__ == '__main__':
    if len(sys.argv) == 7 and sys.argv[1] == 'metrics':
        collect_metrics(*sys.argv[2:])
    elif len(sys.argv) >= 4 and sys.argv[1] == 'merge':
        merge_sample_stages(sys.argv[2], sys.argv[3:])
    elif len(sys.argv) >= 4 and sys.argv[1] == 'table':
        merge_qc_table(sys.argv[2], sys.argv[3:])
    else:
        sys.exit(
            'Usage:\n'
            '  collect_quality.py metrics <compleasm|busco> <stage_or_sample> <ortholog_summary> <quast_tsv> <out_csv>\n'
            '  collect_quality.py merge <sample_id> <stage_metrics.csv>...\n'
            '  collect_quality.py table <out_tsv> <sample_metrics.csv>...'
        )
