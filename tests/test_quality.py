"""Unit tests for bin/collect_quality.py."""

import csv
import importlib.util
from pathlib import Path
import tempfile
import unittest

SPEC = importlib.util.spec_from_file_location(
    'collect_quality',
    Path(__file__).resolve().parents[1] / 'bin' / 'collect_quality.py',
)
qc = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(qc)


class CollectQualityTests(unittest.TestCase):
    def test_compleasm_and_busco_stage_merge_and_table(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            compleasm_txt = root / 'compleasm.txt'
            compleasm_txt.write_text(
                '## compleasm version: 0.2.10\n'
                '## lineage: stramenopiles_odb12\n'
                'S:95.27%, 664\nD:4.73%, 33\nF:0.00%, 0\nI:0.00%, 0\nM:0.00%, 0\nN:697\n'
            )
            busco_txt = root / 'busco.txt'
            busco_txt.write_text(
                '# BUSCO version is: 5.8.2\n'
                '\tC:99.1%[S:94.8%,D:4.3%],F:0.3%,M:0.6%,n:697\n'
            )
            quast_tsv = root / 'quast.tsv'
            quast_tsv.write_text(
                'Assembly\tsample\n# contigs\t128\nTotal length\t91390000\nN50\t3300000\nMetric, comma\tval, comma\n'
            )

            stage_files = []
            for stage in qc.STEPS:
                out_csv = root / f'{stage}.csv'
                qc.collect_metrics('compleasm', stage, str(compleasm_txt), str(quast_tsv), str(out_csv))
                stage_files.append(str(out_csv))

            import os
            prev = Path.cwd()
            os.chdir(root)
            try:
                qc.merge_sample_stages('MSU1', list(reversed(stage_files)))
                with (root / 'MSU1.quality_trace.csv').open() as fh:
                    rows = list(csv.DictReader(fh))
                self.assertEqual([r['Step'] for r in rows], list(qc.STEPS.values()))
                self.assertEqual(rows[0]['S'], '95.27%')
                self.assertEqual(rows[0]['Metric, comma'], 'val, comma')

                with (root / 'MSU1.quality_final.csv').open() as fh:
                    final = next(csv.DictReader(fh))
                self.assertEqual(final['file'], 'MSU1.fasta.gz')
                self.assertEqual(final['N50'], '3300000')
            finally:
                os.chdir(prev)

            # Test BUSCO mode + standalone table merge
            b1 = root / 'isoA.csv'
            b2 = root / 'isoB.csv'
            qc.collect_metrics('busco', 'isoB', str(busco_txt), str(quast_tsv), str(b2))
            qc.collect_metrics('busco', 'isoA', str(busco_txt), str(quast_tsv), str(b1))
            table_tsv = root / 'quality.tsv'
            qc.merge_qc_table(str(table_tsv), [str(b2), str(b1)])
            with table_tsv.open() as fh:
                trows = list(csv.DictReader(fh, delimiter='\t'))
            self.assertEqual([r['file'] for r in trows], ['isoA', 'isoB'])
            self.assertEqual(trows[0]['S'], '94.8%')
            self.assertEqual(trows[0]['D'], '4.3%')
            self.assertEqual(trows[0]['N'], '697')

            with self.assertRaises(ValueError):
                qc.merge_sample_stages('MSU1', stage_files[:-1])


if __name__ == '__main__':
    unittest.main()
