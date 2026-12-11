"""End-to-end Nextflow stub tests for targetasm samplesheet assembly and standalone --fasta QC workflows."""

import csv
import gzip
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
NEXTFLOW = shutil.which('nextflow')


def _has_working_jvm() -> bool:
    if not NEXTFLOW:
        return False
    probe = subprocess.run(['java', '-version'], capture_output=True, text=True)
    return probe.returncode == 0


@unittest.skipUnless(_has_working_jvm(), 'nextflow with a working Java runtime not found on PATH')
class PipelineStubTests(unittest.TestCase):
    def _base_env(self, work_root: Path) -> dict[str, str]:
        env = dict(os.environ)
        env['NXF_HOME'] = str(work_root / '.nxf_home')
        env['NXF_WORK'] = str(work_root / 'work')
        env.pop('SLURM_MEM_PER_NODE', None)
        env.pop('SLURM_MEM_PER_CPU', None)
        return env

    def test_single_row_samplesheet_and_prefix_gxdb_with_busco_qc(self):
        with tempfile.TemporaryDirectory(prefix='targetasm-stub-') as tmp:
            root = Path(tmp)
            gx = root / 'gx_dir'
            gx.mkdir()
            (gx / 'all.gxi').write_text('stub')
            qlib = root / 'busco_downloads'
            qlib.mkdir()
            reads = root / 'MSU1.fastq.gz'
            with gzip.open(reads, 'wt') as fh:
                fh.write('@r1\nACGT\n+\nIIII\n')

            sheet = root / 'single.csv'
            sheet.write_text(f'sample,reads,genome_size\nMSU1,{reads},90m\n')

            outdir = root / 'out_single'
            res = subprocess.run(
                [
                    NEXTFLOW, 'run', str(ROOT / 'main.nf'),
                    '-stub-run', '-profile', 'test',
                    '--input', str(sheet),
                    '--gx_db', str(gx / 'all'),
                    '--tax_id', '4762',
                    '--target_coverage', '0',
                    '--quality_library', str(qlib),
                    '--quality_lineage', 'stramenopiles_odb12',
                    '--qc_tool', 'busco',
                    '--outdir', str(outdir),
                ],
                cwd=root,
                env=self._base_env(root),
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, res.stdout + '\n' + res.stderr)
            self.assertNotIn('Unrecognized config option', res.stdout + '\n' + res.stderr)
            self.assertTrue((outdir / 'MSU1.fasta.gz').is_file())
            self.assertTrue((outdir / 'quality' / 'MSU1.quality_trace.csv').is_file())
            self.assertTrue((outdir / 'quality' / 'MSU1.quality_final.csv').is_file())
            self.assertTrue((outdir / 'pipeline_info' / 'software_versions.tsv').is_file())
            cmd_scripts = [p.read_text() for p in (root / 'work').rglob('.command.sh')]
            self.assertTrue(
                any('--hg-size 90m' in s for s in cmd_scripts),
                'Expected hifiasm --hg-size to carry k/m/g suffix (90m), not raw bp',
            )

    def test_multisample_sheet_and_standalone_fasta_qc(self):
        with tempfile.TemporaryDirectory(prefix='targetasm-multi-') as tmp:
            root = Path(tmp)
            gx = root / 'gx_dir'
            gx.mkdir()
            qlib = root / 'compleasm_db'
            qlib.mkdir()
            r1 = root / 'iso1.fastq.gz'
            r2 = root / 'iso2.fq'
            with gzip.open(r1, 'wt') as fh:
                fh.write('@r1\nACGT\n+\nIIII\n')
            r2.write_text('@r2\nTGCA\n+\nIIII\n')

            sheet = root / 'samplesheet.csv'
            sheet.write_text(
                f'sample,reads,genome_size\nA,{r1},25m\nB,{r2},\n'
            )
            outdir = root / 'out_multi'
            res = subprocess.run(
                [
                    NEXTFLOW, 'run', str(ROOT / 'main.nf'),
                    '-stub-run', '-profile', 'test',
                    '--input', str(sheet),
                    '--gx_db', str(gx),
                    '--tax_id', '37360',
                    '--quality_library', str(qlib),
                    '--quality_lineage', 'eukaryota',
                    '--outdir', str(outdir),
                ],
                cwd=root,
                env=self._base_env(root),
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, res.stdout + '\n' + res.stderr)
            self.assertTrue((outdir / 'A.fasta.gz').is_file())
            self.assertTrue((outdir / 'B.fasta.gz').is_file())

            # Test standalone --fasta QC on the two produced assemblies (Nextflow 24/25/26+ compatible)
            qc_tsv = root / 'qc_out' / 'summary.tsv'
            res_qc = subprocess.run(
                [
                    NEXTFLOW, 'run', str(ROOT / 'main.nf'),
                    '-stub-run', '-profile', 'test',
                    '--fasta', f'{outdir}/*.fasta.gz',
                    '--quality_library', str(qlib),
                    '--quality_lineage', 'eukaryota',
                    '--output', str(qc_tsv),
                ],
                cwd=root,
                env=self._base_env(root),
                capture_output=True,
                text=True,
            )
            self.assertEqual(res_qc.returncode, 0, res_qc.stdout + '\n' + res_qc.stderr)
            self.assertTrue(qc_tsv.is_file())
            with qc_tsv.open() as fh:
                rows = list(csv.DictReader(fh, delimiter='\t'))
            self.assertEqual([r['file'] for r in rows], ['A', 'B'])

    def test_slurm_memory_guard_fails_fast(self):
        with tempfile.TemporaryDirectory(prefix='targetasm-slurm-') as tmp:
            root = Path(tmp)
            gx = root / 'gx_dir'
            gx.mkdir()
            reads = root / 's.fastq.gz'
            with gzip.open(reads, 'wt') as fh:
                fh.write('@r1\nACGT\n+\nIIII\n')
            sheet = root / 'slurm.csv'
            sheet.write_text(f'sample,reads\ns,{reads}\n')

            env = self._base_env(root)
            env['SLURM_MEM_PER_NODE'] = '512'
            res = subprocess.run(
                [
                    NEXTFLOW, 'run', str(ROOT / 'main.nf'),
                    '-stub-run',
                    '--input', str(sheet),
                    '--gx_db', str(gx),
                    '--tax_id', '4762',
                    '--threads', '1',
                ],
                cwd=root,
                env=env,
                capture_output=True,
                text=True,
            )
            self.assertNotEqual(res.returncode, 0)
            self.assertIn('exceeds available memory', res.stdout + res.stderr)


if __name__ == '__main__':
    unittest.main()
