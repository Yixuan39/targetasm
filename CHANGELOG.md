# Changelog

All notable changes to `targetasm` are documented in this file.

## [0.3.0] - 2026-11-26

### Added
- Support both single-sample `--reads` and multi-sample `--input` CSV/TSV samplesheets (`reads`, optional `sample` and `target_bases`).
- `--qc_tool compleasm|busco` (default: `compleasm`) supporting official `BUSCO v5.8.2` (`--offline`) alongside `Compleasm v0.2.10`.
- Built-in `-entry QC` workflow in `main.nf` (`--fasta`, `--output`, `--quality_library`, `--quality_lineage`, `--qc_tool`), replacing the standalone `run_fasta_quality_table.nf` script.
- Native `conda` and `test` profiles plus `pipeline_info/software_versions.tsv` and `execution_trace.tsv`.
- `--gx_db` accepts either the FCS-GX database directory or its `/path/to/all` prefix for backward compatibility with `0.1.0`.

### Fixed
- Eliminated read-recruitment non-determinism and split-read duplication: `SAMTOOLS_RECRUIT` now excludes supplementary and secondary alignments (`-F 0x904`) and sorts mapped reads by name (`samtools sort -N`) prior to `samtools fastq -n`, making downstream `rasusa --seed` subsampling invariant to `minimap2` multithreading order.
- `COMPLEASM_RUN` copies the local lineage library into the task work directory (`stageInMode 'copy'`) so parallel QC tasks never mutate shared library metadata.

### Changed
- Replaced vendored `nf-core` module/snapshot boilerplate with concise, self-contained DSL2 modules (`modules/assembly.nf`, `modules/qc.nf`) pinned to BioContainers (`metaMDBG 1.2`, `ncbi-fcs-gx 0.5.5`, `minimap2 2.28`, `samtools 1.22.1`, `rasusa 2.2.2`, `hifiasm 0.25.0`, `gfatools 0.5.5`, `compleasm 0.2.10`, `busco 5.8.2`, `quast 5.3.0`).

## [0.1.0] - 2026-09-06

Initial release of `targetasm` for reference-independent recovery of target eukaryotic genomes from contaminated PacBio HiFi read sets.
