process RASUSA_SUBSET {
    tag "${meta.id}"
    label 'process_single'
    conda 'bioconda::rasusa=2.2.2'
    container 'quay.io/biocontainers/rasusa:2.2.2--hc1c3326_0'

    input:
    tuple val(meta), path(reads)

    output:
    tuple val(meta), path('*.subsampled.fastq.gz'), emit: reads
    path 'versions.yml',                            topic: versions

    script:
    def args   = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    rasusa reads ${args} -O g -o ${prefix}.subsampled.fastq.gz ${reads}
    printf '"%s":\\n    rasusa: %s\\n' "${task.process}" "\$(rasusa --version | sed 's/^rasusa //')" > versions.yml
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    cp ${reads} ${prefix}.subsampled.fastq.gz
    : > versions.yml
    """
}
