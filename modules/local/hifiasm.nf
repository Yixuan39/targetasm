process HIFIASM_ASSEMBLE {
    tag "${meta.id}"
    label 'process_high'
    conda 'bioconda::hifiasm=0.25.0'
    container 'quay.io/biocontainers/hifiasm:0.25.0--h5ca1c30_0'

    input:
    tuple val(meta), path(reads)

    output:
    tuple val(meta), path('*.p_ctg.gfa'), emit: gfa
    path 'versions.yml',                  topic: versions

    script:
    def args   = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    hifiasm -t ${task.cpus} ${args} -o ${prefix} ${reads}
    printf '"%s":\\n    hifiasm: %s\\n' "${task.process}" "\$(hifiasm --version)" > versions.yml
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    printf 'H\\tVN:Z:1.0\\nS\\tctg1\\tACGT\\n' > ${prefix}.p_ctg.gfa
    : > versions.yml
    """
}
