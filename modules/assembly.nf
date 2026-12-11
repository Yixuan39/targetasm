nextflow.enable.dsl = 2

process METAMDBG_ASSEMBLE {
    tag "${meta.id}"
    label 'process_high'
    publishDir "${params.outdir}/metaMDBG", mode: 'copy', pattern: '*.metamdbg.fasta.gz', enabled: params.keep_intermediates

    input:
    tuple val(meta), path(reads)

    output:
    tuple val(meta), path("${meta.id}.metamdbg.fasta.gz"), emit: assembly
    val "METAMDBG_ASSEMBLE\tmetaMDBG\t1.2", emit: versions

    script:
    """
    set -euo pipefail
    metaMDBG asm --out-dir mdbg_out --in-hifi ${reads} --threads ${task.cpus}
    mv mdbg_out/contigs.fasta.gz ${meta.id}.metamdbg.fasta.gz
    """

    stub:
    """
    printf '>ctg1\\nACGT\\n' | gzip -n > ${meta.id}.metamdbg.fasta.gz
    """
}

process FCS_GX_CLEAN {
    tag "${meta.id} (${stage_label})"
    label 'process_fcsgx'
    publishDir "${params.outdir}/fcs_gx", mode: 'copy', pattern: '*.fcs_gx_report.txt'
    publishDir { is_final ? "${params.outdir}" : "${params.outdir}/fcs_gx" },
        mode: 'copy',
        pattern: '*.clean.fasta.gz',
        saveAs: { _fn ->
            is_final ? "${meta.id}.fasta.gz"
                : (params.keep_intermediates ? "${meta.id}.${stage_label}.fasta.gz" : null)
        }

    input:
    tuple val(meta), path(assembly)
    path gx_db
    val tax_id
    val stage_label
    val is_final

    output:
    tuple val(meta), path("${meta.id}.${stage_label}.clean.fasta.gz"), emit: clean_fasta
    tuple val(meta), path("${meta.id}.${stage_label}.fcs_gx_report.txt"), emit: report
    val "FCS_GX_CLEAN\tfcs-gx\t0.5.5", emit: versions

    script:
    def prefix = "${meta.id}.${stage_label}"
    """
    set -euo pipefail
    export GX_NUM_CORES=${task.cpus}

    run_gx.py \\
        --fasta ${assembly} \\
        --tax-id ${tax_id} \\
        --gx-db ${gx_db} \\
        --out-dir . \\
        --out-basename ${prefix}

    if [[ "${assembly}" == *.gz ]]; then
        gzip -dc ${assembly} > input.fasta
    else
        cp ${assembly} input.fasta
    fi

    gx clean-genome \\
        --input input.fasta \\
        --action-report ${prefix}.fcs_gx_report.txt \\
        --output cleaned.fasta

    gzip -nc cleaned.fasta > ${prefix}.clean.fasta.gz
    rm -f input.fasta cleaned.fasta
    """

    stub:
    def prefix = "${meta.id}.${stage_label}"
    """
    : > ${prefix}.fcs_gx_report.txt
    printf '>ctg1\\nACGT\\n' | gzip -n > ${prefix}.clean.fasta.gz
    """
}

process MINIMAP2_MAP {
    tag "${meta.id}"
    label 'process_high'

    input:
    tuple val(meta), path(reads), path(draft_assembly)

    output:
    tuple val(meta), path("${meta.id}.mapped.sam"), emit: sam
    val "MINIMAP2_MAP\tminimap2\t2.28", emit: versions

    script:
    """
    set -euo pipefail
    minimap2 -ax map-hifi --secondary=no -t ${task.cpus} ${draft_assembly} ${reads} -o ${meta.id}.mapped.sam
    """

    stub:
    """
    printf '@HD\\tVN:1.6\\tSO:unsorted\\n@SQ\\tSN:ctg1\\tLN:4\\nr1\\t0\\tctg1\\t1\\t60\\t4M\\t*\\t0\\t0\\tACGT\\tIIII\\n' > ${meta.id}.mapped.sam
    """
}

process SAMTOOLS_RECRUIT {
    tag "${meta.id}"
    label 'process_low'
    publishDir "${params.outdir}/minimap2", mode: 'copy', pattern: '*.recruited.fastq.gz', enabled: params.keep_intermediates

    input:
    tuple val(meta), path(sam)

    output:
    tuple val(meta), path("${meta.id}.recruited.fastq.gz"), emit: reads
    val "SAMTOOLS_RECRUIT\tsamtools\t1.22.1", emit: versions

    script:
    // Exclude unmapped (0x4), secondary (0x100), and supplementary (0x800) records (-F 0x904)
    // so split alignments never duplicate reads, and sort by read name (-N) so output order
    // is invariant to minimap2 thread scheduling before rasusa subsampling.
    """
    set -euo pipefail
    samtools view -u -F 0x904 -@ ${task.cpus} ${sam} \\
        | samtools sort -N -@ ${task.cpus} -T sort_tmp - \\
        | samtools fastq -n - \\
        | gzip -nc > ${meta.id}.recruited.fastq.gz
    """

    stub:
    """
    printf '@r1\\nACGT\\n+\\nIIII\\n' | gzip -n > ${meta.id}.recruited.fastq.gz
    """
}

process RASUSA_SUBSET {
    tag "${meta.id} (${meta.target_bases} bp)"
    label 'process_single'
    publishDir "${params.outdir}/rasusa", mode: 'copy', pattern: '*.subsampled.fastq.gz', enabled: params.keep_intermediates

    input:
    tuple val(meta), path(reads)
    val seed

    output:
    tuple val(meta), path("${meta.id}.subsampled.fastq.gz"), emit: reads
    val "RASUSA_SUBSET\trasusa\t2.2.2", emit: versions

    script:
    """
    set -euo pipefail
    rasusa reads \\
        --bases ${meta.target_bases} \\
        --seed ${seed} \\
        --output-type g \\
        --output ${meta.id}.subsampled.fastq.gz \\
        ${reads}
    """

    stub:
    """
    cp ${reads} ${meta.id}.subsampled.fastq.gz
    """
}

process HIFIASM_ASSEMBLE {
    tag "${meta.id}"
    label 'process_high'

    input:
    tuple val(meta), path(reads)

    output:
    tuple val(meta), path("${meta.id}.p_ctg.gfa"), emit: gfa
    val "HIFIASM_ASSEMBLE\thifiasm\t0.25.0", emit: versions

    script:
    def opts = params.hifiasm_option ? params.hifiasm_option.toString().trim() : ''
    def hasCovOverride = (opts =~ /(?:^|\s)--(?:hg-size|hom-cov)(?:\s|=|$)/) as boolean
    def hgOpt = (meta.hg_size != null && !hasCovOverride) ? "--hg-size ${meta.hg_size}" : ''
    """
    set -euo pipefail
    hifiasm -t ${task.cpus} ${opts} ${hgOpt} --primary -o ${meta.id} ${reads}
    """

    stub:
    def opts = params.hifiasm_option ? params.hifiasm_option.toString().trim() : ''
    def hasCovOverride = (opts =~ /(?:^|\s)--(?:hg-size|hom-cov)(?:\s|=|$)/) as boolean
    def hgOpt = (meta.hg_size != null && !hasCovOverride) ? "--hg-size ${meta.hg_size}" : ''
    """
    # hifiasm -t ${task.cpus} ${opts} ${hgOpt} --primary -o ${meta.id} ${reads}
    printf 'H\\tVN:Z:1.0\\nS\\tctg1\\tACGT\\n' > ${meta.id}.p_ctg.gfa
    """
}

process GFATOOLS_GFA2FA {
    tag "${meta.id}"
    label 'process_single'
    publishDir "${params.outdir}/hifiasm", mode: 'copy', pattern: '*.hifiasm.fasta.gz', enabled: params.keep_intermediates

    input:
    tuple val(meta), path(gfa)

    output:
    tuple val(meta), path("${meta.id}.hifiasm.fasta.gz"), emit: fasta
    val "GFATOOLS_GFA2FA\tgfatools\t0.5.5", emit: versions

    script:
    """
    set -euo pipefail
    gfatools gfa2fa ${gfa} | gzip -nc > ${meta.id}.hifiasm.fasta.gz
    """

    stub:
    """
    printf '>ctg1\\nACGT\\n' | gzip -n > ${meta.id}.hifiasm.fasta.gz
    """
}
