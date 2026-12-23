# targetasm

Target eukaryotic genome assembly from mixed PacBio HiFi read sets.

![targetasm workflow](image/targetasm-pipeline.svg)

`targetasm` assembles mixed or contaminated HiFi reads as a metagenome (`metaMDBG`), removes non-target contigs (`NCBI FCS-GX`), recruits primary reads (`minimap2` + `samtools`), optionally normalizes coverage (`rasusa`), reassembles target contigs (`hifiasm` + `gfatools`), and runs a final `FCS-GX` screen. When `--quality_library` is provided, it tracks contiguity (`QUAST`) and ortholog completeness (`compleasm` or `BUSCO`) across all four assembly checkpoints, or evaluates existing assemblies via `--fasta`.

## Requirements

- Nextflow `>= 25.10` (`singularity`, `apptainer`, `docker`, or `conda`)
- NCBI FCS-GX database (~470 GB, ~500 GB RAM; stage `--gx_db` on `/dev/shm` or node-local NVMe scratch to avoid shared-filesystem random I/O stalls)
- Optional local lineage directory for `compleasm` or `busco`

## Quick Start

### Assembly (`--input`)

```csv
sample,reads,genome_size
MSU-1,/path/to/MSU1.fastq.gz,90m
SC1982,/path/to/SC1982.fastq.gz,90m
OR502AA,/path/to/OR502AA.fastq.gz,80m
UA202013,/path/to/UA202013.fastq.gz,60m
```

```bash
nextflow run Yixuan39/targetasm -r 1.0.0 \
  -profile slurm,singularity \
  --input samplesheet.csv \
  --gx_db /dev/shm/fcs-gx-db \
  --tax_id 4762 \
  --quality_library /path/to/compleasm_db \
  --quality_lineage stramenopiles \
  --qc_tool compleasm \
  --outdir results
```

Omit `--quality_library` and `--quality_lineage` to skip optional four-stage QC.

### Standalone FASTA QC (`--fasta`)

```bash
nextflow run Yixuan39/targetasm -r 1.0.0 \
  -profile singularity \
  --fasta '/path/to/assemblies/*.fasta.gz' \
  --quality_library /path/to/compleasm_db \
  --quality_lineage stramenopiles \
  --qc_tool compleasm \
  --output quality.tsv
```

## Parameters

| Parameter | Default | Description |
| --- | --- | --- |
| `--input` | `null` | CSV/TSV samplesheet (`reads`; optional `sample`, `genome_size`, `target_coverage`). |
| `--gx_db` | `null` | FCS-GX database directory. |
| `--tax_id` | `null` | Target NCBI taxonomy ID for FCS-GX screening. |
| `--genome_size` | `null` | Expected haploid size (e.g. `90m`) if omitted from samplesheet; sets `rasusa` budget and `hifiasm --hg-size`. |
| `--target_coverage` | `60` | Target `rasusa` depth when `genome_size` is set (`0` disables subsampling). |
| `--rasusa_seed` | `0` | Random seed for `rasusa`. |
| `--hifiasm_option` | `'-l 2'` | Extra `hifiasm` arguments alongside `--primary`. |
| `--threads` | `24` | Max CPUs per multi-threaded task. |
| `--fcs_gx_memory` | `'500 GB'` | Memory requested for FCS-GX tasks. |
| `--keep_intermediates` | `false` | Publish intermediate drafts and recruited/subsampled reads. |
| `--quality_library` | `null` | Local `compleasm` or `BUSCO` download directory to enable QC. |
| `--quality_lineage` | `''` | Lineage name for `compleasm` (e.g. `stramenopiles`) or `BUSCO` (e.g. `stramenopiles_odb12`). |
| `--qc_tool` | `'compleasm'` | `'compleasm'` or `'busco'`. |
| `--fasta` | `null` | Input FASTA glob/path for standalone QC mode. |
| `--output` | `'quality.tsv'` | Output TSV path for `--fasta` mode. |
| `--outdir` | `'.'` | Output directory for assembly mode. |

## Outputs

```text
results/
  <sample>.fasta.gz
  fcs_gx/<sample>.fcs_{initial,final}.fcs_gx_report.txt
  quality/<sample>.quality_{trace,final}.csv   # when --quality_library is set
  pipeline_info/{execution_trace.tsv,software_versions.yml}
```

## License

MIT License. See [LICENSE](LICENSE).
