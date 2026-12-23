process FCS_GX_CLEAN {
    tag "${meta.id}"
    label 'process_fcsgx'
    conda 'bioconda::ncbi-fcs-gx=0.5.5'
    container 'quay.io/biocontainers/ncbi-fcs-gx:0.5.5--h9948957_0'

    input:
    tuple val(meta), path(assembly)
    path gx_db
    val tax_id

    output:
    tuple val(meta), path('*.clean.fasta.gz'),    emit: clean_fasta
    tuple val(meta), path('*.fcs_gx_report.txt'), emit: report
    path 'versions.yml',                          topic: versions

    script:
    def args   = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    export GX_NUM_CORES=${task.cpus}
    run_gx.py ${args} --fasta ${assembly} --tax-id ${tax_id} --gx-db ${gx_db} --out-dir . --out-basename ${prefix}
    gzip -cdf ${assembly} > input.fasta
    gx clean-genome --input input.fasta --action-report ${prefix}.fcs_gx_report.txt --output cleaned.fasta
    gzip -nc cleaned.fasta > ${prefix}.clean.fasta.gz
    rm -f input.fasta cleaned.fasta
    printf '"%s":\\n    fcs-gx: %s\\n' "${task.process}" "\$(gx --help 2>&1 | sed -n 's/.*git:v\\([^;]*\\).*/\\1/p')" > versions.yml
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    : > ${prefix}.fcs_gx_report.txt
    printf '>ctg1\\nACGT\\n' | gzip -nc > ${prefix}.clean.fasta.gz
    : > versions.yml
    """
}
