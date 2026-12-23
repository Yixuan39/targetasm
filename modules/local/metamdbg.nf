process METAMDBG_ASSEMBLE {
    tag "${meta.id}"
    label 'process_high'
    conda 'bioconda::metamdbg=1.2'
    container 'quay.io/biocontainers/metamdbg:1.2--h077b44d_0'

    input:
    tuple val(meta), path(reads)

    output:
    tuple val(meta), path('*.metamdbg.fasta.gz'), emit: assembly
    path 'versions.yml',                          topic: versions

    script:
    def args   = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    metaMDBG asm ${args} --out-dir mdbg_out --in-hifi ${reads} --threads ${task.cpus}
    mv mdbg_out/contigs.fasta.gz ${prefix}.metamdbg.fasta.gz
    rm -rf mdbg_out
    printf '"%s":\\n    metamdbg: %s\\n' "${task.process}" "\$(metaMDBG --version | sed -n 's/.*Version: //p')" > versions.yml
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    printf '>ctg1\\nACGT\\n' | gzip -nc > ${prefix}.metamdbg.fasta.gz
    printf '"%s":\\n    metamdbg: stub\\n' "${task.process}" > versions.yml
    """
}
