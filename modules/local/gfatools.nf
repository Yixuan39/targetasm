process GFATOOLS_GFA2FA {
    tag "${meta.id}"
    label 'process_single'
    conda 'bioconda::gfatools=0.5.5'
    container 'quay.io/biocontainers/gfatools:0.5.5--h577a1d6_0'

    input:
    tuple val(meta), path(gfa)

    output:
    tuple val(meta), path('*.hifiasm.fasta.gz'), emit: fasta
    path 'versions.yml',                         topic: versions

    script:
    def args   = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    gfatools gfa2fa ${args} ${gfa} | gzip -nc > ${prefix}.hifiasm.fasta.gz
    printf '"%s":\\n    gfatools: %s\\n' "${task.process}" "\$(gfatools version | sed -n 's/^gfatools: //p')" > versions.yml
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    printf '>ctg1\\nACGT\\n' | gzip -nc > ${prefix}.hifiasm.fasta.gz
    : > versions.yml
    """
}
