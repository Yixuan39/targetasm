# Changelog

## [1.0.0] - 2026-12-22

Initial release of `targetasm` for target eukaryotic genome assembly from mixed PacBio HiFi read sets.

- **Metagenome-first target assembly:** `metaMDBG 1.2` → `NCBI FCS-GX 0.5.5` → deterministic primary-read recruitment (`minimap2 2.28` + `samtools 1.22.1`) → optional `rasusa 2.2.2` subsampling → `hifiasm 0.25.0` + `gfatools 0.5.5` → final `FCS-GX` screen.
- **Samplesheet & standalone QC modes:** Accepts CSV/TSV `--input` samplesheets (`reads`, optional `sample`, `genome_size`, `target_coverage`) and standalone `--fasta` collections (`QUAST 5.3.0` + `compleasm 0.2.10` or `BUSCO 5.8.2`).
- **Portable execution:** Pinned BioContainers and Conda environments (`singularity`, `apptainer`, `docker`, `conda`, `slurm`, and `test` profiles), compatible with Nextflow `>= 25.10` (including `26.04+` strict syntax).
