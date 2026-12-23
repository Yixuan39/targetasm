process SAMTOOLS_RECRUIT {
    tag "${meta.id}"
    label 'process_low'
    conda 'bioconda::samtools=1.22.1'
    container 'quay.io/biocontainers/samtools:1.22.1--h96c455f_0'

    input:
    tuple val(meta), path(sam)

    output:
    tuple val(meta), path('*.recruited.fastq.gz'), emit: reads
    path 'versions.yml',                           topic: versions

    script:
    def args   = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    samtools view -u ${args} -@ ${task.cpus} ${sam} \\
        | samtools sort -N -@ ${task.cpus} -T sort_tmp - \\
        | samtools fastq -n - \\
        | gzip -nc > ${prefix}.recruited.fastq.gz
    printf '"%s":\\n    samtools: %s\\n' "${task.process}" "\$(samtools --version | sed -n '1s/^samtools //p')" > versions.yml
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    printf '@r1\\nACGT\\n+\\nIIII\\n' | gzip -nc > ${prefix}.recruited.fastq.gz
    : > versions.yml
    """
}
