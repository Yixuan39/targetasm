process COMPLEASM_RUN {
    tag "${meta.id}"
    label 'process_medium'
    stageInMode 'copy'
    conda 'bioconda::compleasm=0.2.10'
    container 'quay.io/biocontainers/compleasm:0.2.10--pyhdfd78af_0'

    input:
    tuple val(meta), path(assembly)
    path library_path
    val lineage

    output:
    tuple val(meta), path('*.compleasm_summary.txt'), emit: summary
    path 'versions.yml',                              topic: versions

    script:
    def args   = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    compleasm run ${args} --assembly_path ${assembly} --output_dir compleasm_out --threads ${task.cpus} --library_path ${library_path} --lineage ${lineage}
    cp compleasm_out/summary.txt ${prefix}.compleasm_summary.txt
    printf '"%s":\\n    compleasm: %s\\n' "${task.process}" "\$(compleasm --version | sed 's/^compleasm //')" > versions.yml
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    printf 'S:95.00%%, 95\\nD:3.00%%, 3\\nF:1.00%%, 1\\nI:0.00%%, 0\\nM:1.00%%, 1\\nN:100\\n' > ${prefix}.compleasm_summary.txt
    printf '"%s":\\n    compleasm: stub\\n' "${task.process}" > versions.yml
    """
}
