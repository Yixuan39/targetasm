# targetasm

Reference-independent target eukaryotic genome assembly from mixed PacBio HiFi read sets.

`targetasm` is a concise Nextflow DSL2 workflow for recovering contiguous eukaryotic genomes when target DNA is sequenced together with host, symbiont, microbial, or environmental contaminants (such as obligate biotrophic plant pathogens).

## Workflow Overview

![targetasm workflow](image/targetasm-pipeline.svg)

1. **`metaMDBG` (`1.2`)** assembles the mixed HiFi library as a metagenome without collapsing low-divergence contigs across organisms.
2. **`FCS-GX` (`0.5.5`, round 1)** screens the metagenomic draft against the NCBI FCS-GX database and retains contigs consistent with `--tax_id`.
3. **`minimap2` (`2.28`) + `samtools` (`1.22.1`)** maps the original HiFi reads back to the cleaned draft, excludes unmapped, secondary, and supplementary alignments (`-F 0x904`), and sorts reads deterministically by name (`samtools sort -N`) before FASTQ extraction.
4. **`rasusa` (`2.2.2`, optional)** deterministically downsamples recruited reads to `genome_size * target_coverage` (default `60x`) when `genome_size` is provided and `target_coverage > 0`.
5. **`hifiasm` (`0.25.0`) + `gfatools` (`0.5.5`)** reassembles the recruited target reads into contiguous primary contigs, anchoring homozygous coverage estimation with `--hg-size` when `genome_size` is provided.
6. **`FCS-GX` (`0.5.5`, round 2)** performs a final taxonomic contamination screen and publishes `<sample>.fasta.gz`.
7. **Optional 4-stage QC (`Compleasm 0.2.10` or `BUSCO 5.8.2` + `QUAST 5.3.0`)** tracks assembly completeness and contiguity across all four assembly checkpoints (`metaMDBG`, `FCS-GX` round 1, `hifiasm`, `FCS-GX` round 2), or evaluates standalone FASTA collections via `--fasta`.

## Requirements

- Nextflow `>= 24.04` (compatible with Nextflow `24.x`, `25.x`, and `26.04+` strict parser)
- Container runtime (`singularity`, `apptainer`, or `docker`) or `conda`
- NCBI FCS-GX database (~470 GB; [FCS-GX quickstart](https://github.com/ncbi/fcs/wiki/FCS-GX-quickstart)) and ~500 GB RAM for FCS-GX screening tasks
  - **Storage performance tip:** Because `FCS-GX` performs random memory-mapped lookups across its ~470 GB index (`all.gxi`), place or stage `--gx_db` on RAM disk (`/dev/shm`) or node-local NVMe scratch (`$TMPDIR` / `/scratch`) rather than shared network storage (`/share`, NFS, Lustre, GPFS) to avoid multi-hour random I/O stalls.
- Optional local lineage database for `compleasm` (`compleasm download <lineage> -L <dir>`) or `busco` (`busco --download <lineage> --download_path <dir>`)

## Quick Start

### Target genome assembly (`--input`)

Create a `samplesheet.csv` (or `.tsv`) with a `reads` column and optional `sample`, `genome_size` (in bp or with `k`/`m`/`g` suffix), and `target_coverage` columns:

```csv
sample,reads,genome_size
MSU-1,/path/to/MSU1.fastq.gz,90m
SC1982,/path/to/SC1982.fastq.gz,90m
OR502AA,/path/to/OR502AA.fastq.gz,80m
UA202013,/path/to/UA202013.fastq.gz,60m
```

```bash
nextflow run Yixuan39/targetasm -r 0.1.0 \
  -profile slurm,singularity \
  --input samplesheet.csv \
  --gx_db /dev/shm/fcs-gx-db \
  --tax_id 4762 \
  --rasusa_seed 2025 \
  --quality_library /path/to/compleasm_db \
  --quality_lineage stramenopiles \
  --qc_tool compleasm \
  --outdir results
```

### Standalone FASTA Quality Table (`--fasta`)

Evaluate any set of existing FASTA assemblies with `Compleasm` (or `BUSCO`) and `QUAST` and merge all metrics into a single tab-separated table:

```bash
nextflow run Yixuan39/targetasm -r 0.1.0 \
  -profile singularity \
  --fasta '/path/to/assemblies/*.fasta.gz' \
  --quality_library /path/to/compleasm_db \
  --quality_lineage stramenopiles \
  --qc_tool compleasm \
  --output quality.tsv
```

Switch `--qc_tool busco` (with a `busco --download` directory as `--quality_library` and e.g. `stramenopiles_odb12` as `--quality_lineage`) to run official `BUSCO v5.8.2` instead of `Compleasm`.

## Parameters

| Parameter | Default | Description |
| --- | --- | --- |
| `--input` | `null` | CSV/TSV samplesheet with `reads` and optional `sample`, `genome_size`, `target_coverage`. |
| `--gx_db` | `null` | FCS-GX database directory (or `/path/to/all` prefix); stage on `/dev/shm` or local NVMe scratch for fast random I/O. |
| `--tax_id` | `null` | Target NCBI taxonomy ID for FCS-GX screening. |
| `--genome_size` | `null` | Expected haploid genome size (e.g. `90m`, `80m`, `25m`) when omitted from samplesheet; sets `rasusa` base budget (`genome_size * target_coverage`) and `hifiasm --hg-size`. |
| `--target_coverage` | `60` | Target sequencing coverage for `rasusa` subsampling when `genome_size` is provided (`0` disables downsampling while keeping `hifiasm --hg-size`). |
| `--rasusa_seed` | `0` | Random seed for deterministic `rasusa` subsampling. |
| `--hifiasm_option` | `'-l 2'` | Extra options passed to `hifiasm` alongside `--primary`. |
| `--threads` | `24` | Maximum CPUs per multi-threaded task (memory scales at 8 GB/CPU). |
| `--fcs_gx_memory` | `'500 GB'` | Memory requested for FCS-GX screening processes. |
| `--keep_intermediates` | `false` | Publish intermediate assemblies and recruited/subsampled reads. |
| `--quality_library` | `null` | Local Compleasm or BUSCO download directory to enable 4-stage QC. |
| `--quality_lineage` | `''` | Lineage name (`stramenopiles` or `stramenopiles_odb12`). |
| `--qc_tool` | `'compleasm'` | Ortholog completeness tool: `'compleasm'` or `'busco'`. |
| `--fasta` | `null` | Input FASTA glob/path for standalone FASTA QC mode (mutually exclusive with `--input`). |
| `--output` | `'quality.tsv'` | Output TSV path for standalone `--fasta` QC mode. |
| `--outdir` | `'.'` | Output directory for workflow results. |

## Outputs

```text
results/
  <sample>.fasta.gz
  fcs_gx/
    <sample>.fcs_initial.fcs_gx_report.txt
    <sample>.fcs_final.fcs_gx_report.txt
  quality/                           # when --quality_library is set
    <sample>.quality_trace.csv
    <sample>.quality_final.csv
  pipeline_info/
    execution_trace.tsv
    software_versions.tsv
```

## License

MIT License. See [LICENSE](LICENSE).
