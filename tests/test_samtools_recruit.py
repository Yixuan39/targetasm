"""Regression test for deterministic, deduplicated read recruitment via samtools."""

import shutil
import subprocess
import tempfile
from pathlib import Path
import unittest

SAMTOOLS = shutil.which('samtools')

HEADER = '@HD\tVN:1.6\tSO:unsorted\n@SQ\tSN:ctg1\tLN:100\n'
RECORDS = [
    # Primary mapped reads
    'read10\t0\tctg1\t1\t60\t4M\t*\t0\t0\tACGT\tIIII\n',
    'read2\t16\tctg1\t10\t60\t4M\t*\t0\t0\tAACC\tHHHH\n',
    'read1\t0\tctg1\t20\t60\t4M\t*\t0\t0\tGGGG\tJJJJ\n',
    # Split supplementary alignment of read1 (0x800 = 2048) — must NOT duplicate read1!
    'read1\t2048\tctg1\t60\t60\t4M\t*\t0\t0\tGGGG\tJJJJ\n',
    # Secondary alignment of read2 (0x100 = 256) — must be excluded!
    'read2\t256\tctg1\t70\t0\t4M\t*\t0\t0\tAACC\tHHHH\n',
    # Unmapped read (0x4 = 4) — must be excluded!
    'unmapped99\t4\t*\t0\t0\t*\t*\t0\t0\tAAAA\tKKKK\n',
]


@unittest.skipUnless(SAMTOOLS, 'samtools not installed on PATH')
class SamtoolsRecruitTests(unittest.TestCase):
    def _run_pipeline(self, sam_path: Path, work_dir: Path) -> str:
        cmd = (
            f"{SAMTOOLS} view -u -F 0x904 {sam_path} "
            f"| {SAMTOOLS} sort -N -T {work_dir / 'tmp'} - "
            f"| {SAMTOOLS} fastq -n -"
        )
        res = subprocess.run(['/bin/bash', '-euo', 'pipefail', '-c', cmd], capture_output=True, text=True)
        self.assertEqual(res.returncode, 0, res.stderr)
        return res.stdout

    def test_order_invariance_and_supplementary_filtering(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            sam_a = root / 'order_a.sam'
            sam_b = root / 'order_b.sam'
            sam_a.write_text(HEADER + ''.join(RECORDS))
            sam_b.write_text(HEADER + ''.join(reversed(RECORDS)))

            fq_a = self._run_pipeline(sam_a, root)
            fq_b = self._run_pipeline(sam_b, root)

            # Identical output regardless of minimap2 thread emission order
            self.assertEqual(fq_a, fq_b)

            headers = [line for line in fq_a.splitlines() if line.startswith('@')]
            # Lexicographical ASCII name sort (-N): read1, read10, read2; no duplicate read1 and no unmapped99
            self.assertEqual(headers, ['@read1', '@read10', '@read2'])
            # Reverse-mapped read2 (flag 16, SEQ=AACC) is reverse-complemented to GGTT by samtools fastq
            lines = fq_a.splitlines()
            read2_idx = lines.index('@read2')
            self.assertEqual(lines[read2_idx + 1], 'GGTT')


if __name__ == '__main__':
    unittest.main()
