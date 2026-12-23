process QUAST_RUN {
    tag "${meta.id}"
    label 'process_medium'
    conda 'bioconda::quast=5.3.0'
    container 'quay.io/biocontainers/quast:5.3.0--py313pl5321h5ca1c30_2'

    input:
    tuple val(meta), path(assembly)

    output:
    tuple val(meta), path('*.quast_report.tsv'), emit: report
    path 'versions.yml',                         topic: versions

    script:
    def args   = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    quast ${args} --output-dir quast_out --threads ${task.cpus} ${assembly}
    cp quast_out/report.tsv ${prefix}.quast_report.tsv
    printf '"%s":\\n    quast: %s\\n' "${task.process}" "\$(quast --version 2>/dev/null | sed 's/^QUAST v//')" > versions.yml
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    printf 'Assembly\\t${prefix}\\n# contigs\\t10\\nTotal length\\t50000000\\nN50\\t2500000\\nGC (%%)\\t45.0\\n' > ${prefix}.quast_report.tsv
    printf '"%s":\\n    quast: stub\\n' "${task.process}" > versions.yml
    """
}
