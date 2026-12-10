# Changelog

All notable changes to `targetasm` are documented in this file.

## [0.1.0] - 2026-12-09

Initial release of `targetasm` for reference-independent recovery of target eukaryotic genomes from mixed PacBio HiFi read sets.

### Highlights
- **Metagenome-first target assembly:** Combines `metaMDBG 1.2`, two rounds of `NCBI FCS-GX 0.5.5`, deterministic primary-read recruitment (`minimap2 2.28` + `samtools 1.22.1` `-F 0x904` + `samtools sort -N`), optional `rasusa 2.2.2` depth normalization (`genome_size * target_coverage`), and `hifiasm 0.25.0` (`--hg-size` anchored by `genome_size`) + `gfatools 0.5.5` primary-contig reassembly.
- **Standard samplesheet input (`--input`):** Accepts CSV/TSV samplesheets (`reads`, optional `sample`, `genome_size`, and `target_coverage`) following `nf-core` conventions.
- **4-stage and standalone FASTA QC (`--fasta`):** Tracks contiguity (`QUAST 5.3.0`) and conserved ortholog completeness (`Compleasm 0.2.10` or official `BUSCO 5.8.2` via `--qc_tool compleasm|busco`) across all four assembly checkpoints or across standalone FASTA collections.
- **Portable execution:** Pinned BioContainers and per-tool Conda definitions with `singularity`, `apptainer`, `docker`, `conda`, `slurm`, and `test` profiles, compatible with Nextflow `>= 24.04` (including Nextflow `26.04+` strict syntax).
