nextflow.enable.dsl = 2

process COMPLEASM_RUN {
    tag "${meta.id}"
    label 'process_high'
    stageInMode 'copy'

    input:
    tuple val(meta), path(assembly)
    path library_path
    val lineage

    output:
    tuple val(meta), path("${meta.id}.compleasm_summary.txt"), emit: summary
    val "COMPLEASM_RUN\tcompleasm\t0.2.10", emit: versions

    script:
    """
    set -euo pipefail
    compleasm run \\
        --assembly_path ${assembly} \\
        --output_dir compleasm_out \\
        --threads ${task.cpus} \\
        --library_path ${library_path} \\
        --lineage ${lineage}
    cp compleasm_out/summary.txt ${meta.id}.compleasm_summary.txt
    """

    stub:
    """
    cat <<'EOF' > ${meta.id}.compleasm_summary.txt
## lineage: ${lineage}
S:95.00%, 95
D:3.00%, 3
F:1.00%, 1
I:0.00%, 0
M:1.00%, 1
N:100
EOF
    """
}

process BUSCO_RUN {
    tag "${meta.id}"
    label 'process_high'

    input:
    tuple val(meta), path(assembly)
    path library_path
    val lineage

    output:
    tuple val(meta), path("${meta.id}.busco_summary.txt"), emit: summary
    val "BUSCO_RUN\tbusco\t5.8.2", emit: versions

    script:
    """
    set -euo pipefail
    if [[ "${assembly}" == *.gz ]]; then
        gzip -dc ${assembly} > input_assembly.fasta
    else
        cp ${assembly} input_assembly.fasta
    fi

    busco \\
        -i input_assembly.fasta \\
        -m genome \\
        -l ${lineage} \\
        --offline \\
        --download_path ${library_path} \\
        -c ${task.cpus} \\
        -f \\
        -o busco_out

    cp busco_out/short_summary*.txt ${meta.id}.busco_summary.txt
    rm -f input_assembly.fasta
    """

    stub:
    """
    cat <<'EOF' > ${meta.id}.busco_summary.txt
# BUSCO version is: 5.8.2
	C:98.0%[S:95.0%,D:3.0%],F:1.0%,M:1.0%,n:100
EOF
    """
}

process QUAST_RUN {
    tag "${meta.id}"
    label 'process_high'

    input:
    tuple val(meta), path(assembly)

    output:
    tuple val(meta), path("${meta.id}.quast_report.tsv"), emit: report
    val "QUAST_RUN\tquast\t5.3.0", emit: versions

    script:
    """
    set -euo pipefail
    quast --output-dir quast_out --threads ${task.cpus} --eukaryote ${assembly}
    cp quast_out/report.tsv ${meta.id}.quast_report.tsv
    """

    stub:
    """
    printf 'Assembly\\t${meta.id}\\n# contigs\\t10\\nTotal length\\t50000000\\nN50\\t2500000\\nGC (%%)\\t45.0\\n' > ${meta.id}.quast_report.tsv
    """
}

process COLLECT_STAGE_METRICS {
    tag "${meta.id}"
    label 'process_single'

    input:
    tuple val(meta), path(ortholog_summary), path(quast_report)
    val qc_tool

    output:
    tuple val(meta), path("${meta.id}.metrics.csv"), emit: metrics

    script:
    """
    collect_quality.py metrics ${qc_tool} "${meta.stage}" ${ortholog_summary} ${quast_report} "${meta.id}.metrics.csv"
    """

    stub:
    """
    collect_quality.py metrics ${qc_tool} "${meta.stage}" ${ortholog_summary} ${quast_report} "${meta.id}.metrics.csv"
    """
}

process MERGE_SAMPLE_QC {
    tag "${sample_id}"
    label 'process_single'
    publishDir "${params.outdir}/quality", mode: 'copy'

    input:
    tuple val(sample_id), path(metrics_files)

    output:
    path "${sample_id}.quality_trace.csv", emit: trace
    path "${sample_id}.quality_final.csv", emit: final_report

    script:
    """
    collect_quality.py merge "${sample_id}" ${metrics_files}
    """

    stub:
    """
    collect_quality.py merge "${sample_id}" ${metrics_files}
    """
}

process MERGE_QC_TABLE {
    tag "quality table"
    label 'process_single'
    publishDir {
        def p = params.output.toString()
        p.contains('/') ? p.substring(0, p.lastIndexOf('/')) : '.'
    }, mode: 'copy', saveAs: {
        def p = params.output.toString()
        p.contains('/') ? p.substring(p.lastIndexOf('/') + 1) : p
    }

    input:
    path metrics_files

    output:
    path "quality_table.tsv", emit: table

    script:
    """
    collect_quality.py table quality_table.tsv ${metrics_files}
    """

    stub:
    """
    collect_quality.py table quality_table.tsv ${metrics_files}
    """
}

workflow ASSEMBLY_QC {
    take:
    ch_assemblies
    library_path
    lineage
    qc_tool

    main:
    QUAST_RUN(ch_assemblies)
    if (qc_tool == 'busco') {
        BUSCO_RUN(ch_assemblies, library_path, lineage)
        ch_ortholog = BUSCO_RUN.out.summary
        ch_qc_ver = BUSCO_RUN.out.versions
    } else {
        COMPLEASM_RUN(ch_assemblies, library_path, lineage)
        ch_ortholog = COMPLEASM_RUN.out.summary
        ch_qc_ver = COMPLEASM_RUN.out.versions
    }

    def ch_joined = ch_ortholog.join(QUAST_RUN.out.report, failOnDuplicate: true, failOnMismatch: true)
    COLLECT_STAGE_METRICS(ch_joined, qc_tool)

    emit:
    metrics  = COLLECT_STAGE_METRICS.out.metrics
    versions = QUAST_RUN.out.versions.mix(ch_qc_ver)
}
