process BUSCO_RUN {
    tag "${meta.id}"
    label 'process_medium'
    conda 'bioconda::busco=5.8.2'
    container 'quay.io/biocontainers/busco:5.8.2--pyhdfd78af_0'

    input:
    tuple val(meta), path(assembly)
    path library_path
    val lineage

    output:
    tuple val(meta), path('*.busco_summary.txt'), emit: summary
    path 'versions.yml',                          topic: versions

    script:
    def args   = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    gzip -cdf ${assembly} > input_assembly.fasta
    busco ${args} -i input_assembly.fasta -m genome -l ${lineage} --offline --download_path ${library_path} -c ${task.cpus} -f -o busco_out
    cp busco_out/short_summary*.txt ${prefix}.busco_summary.txt
    rm -f input_assembly.fasta
    printf '"%s":\\n    busco: %s\\n' "${task.process}" "\$(busco --version 2>/dev/null | sed 's/^BUSCO //')" > versions.yml
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    printf '\\tC:98.0%%[S:95.0%%,D:3.0%%],F:1.0%%,M:1.0%%,n:100\\n' > ${prefix}.busco_summary.txt
    : > versions.yml
    """
}
