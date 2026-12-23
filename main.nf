#!/usr/bin/env nextflow

include { TARGETASM; FASTA_QC } from './workflows/targetasm'

workflow {
    if (params.help) {
        log.info """
targetasm — Target eukaryotic genome assembly from mixed PacBio HiFi read sets

Assembly mode (--input):
  nextflow run Yixuan39/targetasm -r 1.0.0 -profile <singularity|apptainer|docker|conda> \\
    --input samplesheet.csv --gx_db /path/to/fcs-gx --tax_id 4762 --outdir results

Standalone FASTA QC mode (--fasta):
  nextflow run Yixuan39/targetasm -r 1.0.0 -profile <singularity|apptainer|docker|conda> \\
    --fasta '/path/to/*.fasta.gz' --quality_library /path/to/db --quality_lineage stramenopiles --output quality.tsv
""".stripIndent()
        return
    }

    if (params.fasta) {
        FASTA_QC()
    } else {
        TARGETASM()
    }
}
