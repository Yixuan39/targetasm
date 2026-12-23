process MERGE_SAMPLE_QC {
    tag "${meta.id}"
    label 'process_single'
    conda 'conda-forge::python=3.12'
    container 'quay.io/biocontainers/quast:5.3.0--py313pl5321h5ca1c30_2'

    input:
    tuple val(meta), path(ortholog_summaries), path(quast_reports)
    val qc_tool

    output:
    tuple val(meta), path('*.quality_trace.csv'), emit: trace
    tuple val(meta), path('*.quality_final.csv'), emit: final_report

    script:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    collect_quality.py merge ${qc_tool} "${meta.id}" "${prefix}"
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    collect_quality.py merge ${qc_tool} "${meta.id}" "${prefix}"
    """
}

process MERGE_QC_TABLE {
    tag 'quality table'
    label 'process_single'
    conda 'conda-forge::python=3.12'
    container 'quay.io/biocontainers/quast:5.3.0--py313pl5321h5ca1c30_2'

    input:
    path ortholog_summaries
    path quast_reports
    val qc_tool

    output:
    path 'quality_table.tsv', emit: table

    script:
    """
    collect_quality.py table ${qc_tool} quality_table.tsv
    """

    stub:
    """
    collect_quality.py table ${qc_tool} quality_table.tsv
    """
}
