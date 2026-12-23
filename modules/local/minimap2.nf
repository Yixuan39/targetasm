process MINIMAP2_MAP {
    tag "${meta.id}"
    label 'process_high'
    conda 'bioconda::minimap2=2.28'
    container 'quay.io/biocontainers/minimap2:2.28--h577a1d6_4'

    input:
    tuple val(meta), path(reads), path(draft_assembly)

    output:
    tuple val(meta), path('*.mapped.sam'), emit: sam
    path 'versions.yml',                   topic: versions

    script:
    def args   = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    minimap2 ${args} -t ${task.cpus} ${draft_assembly} ${reads} -o ${prefix}.mapped.sam
    printf '"%s":\\n    minimap2: %s\\n' "${task.process}" "\$(minimap2 --version)" > versions.yml
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    printf '@HD\\tVN:1.6\\tSO:unsorted\\n@SQ\\tSN:ctg1\\tLN:4\\nr1\\t0\\tctg1\\t1\\t60\\t4M\\t*\\t0\\t0\\tACGT\\tIIII\\n' > ${prefix}.mapped.sam
    : > versions.yml
    """
}
