include { METAMDBG_ASSEMBLE } from '../modules/local/metamdbg'
include {
    FCS_GX_CLEAN as FCS_GX_INITIAL
    FCS_GX_CLEAN as FCS_GX_FINAL
} from '../modules/local/fcsgx'
include { MINIMAP2_MAP } from '../modules/local/minimap2'
include { SAMTOOLS_RECRUIT } from '../modules/local/samtools'
include { RASUSA_SUBSET } from '../modules/local/rasusa'
include { HIFIASM_ASSEMBLE } from '../modules/local/hifiasm'
include { GFATOOLS_GFA2FA } from '../modules/local/gfatools'
include { MERGE_SAMPLE_QC; MERGE_QC_TABLE } from '../modules/local/collect_quality'
include { ASSEMBLY_QC } from '../subworkflows/local/assembly_qc'

workflow FASTA_QC {
    if (!params.quality_library || !params.quality_lineage) {
        error('Parameters --quality_library and --quality_lineage are required for --fasta QC')
    }
    def ch_fastas = channel
        .fromPath(params.fasta, checkIfExists: true)
        .map { fa ->
            def sample = fa.name.replaceFirst(/\.(fa|fna|fasta)(\.gz)?$/, '')
            tuple([id: sample], fa)
        }

    ASSEMBLY_QC(ch_fastas, file(params.quality_library, checkIfExists: true), params.quality_lineage, params.qc_tool)
    def ch_qc = ASSEMBLY_QC.out.reports.multiMap { _meta, ortho, quast ->
        ortho: ortho
        quast: quast
    }
    MERGE_QC_TABLE(ch_qc.ortho.collect(), ch_qc.quast.collect(), params.qc_tool)
}

workflow TARGETASM {
    if (!params.input) error('Supply --input <samplesheet.csv> or --fasta <glob>')
    if (!params.gx_db) error('Parameter --gx_db is required for FCS-GX')
    if (!params.tax_id) error('Parameter --tax_id is required for FCS-GX')

    def sep = params.input.toString().toLowerCase().endsWith('.tsv') ? '\t' : ','
    def ch_reads = channel
        .fromPath(params.input, checkIfExists: true)
        .splitCsv(header: true, sep: sep, strip: true)
        .map { row ->
            def readsFile = file(row.reads, checkIfExists: true)
            def id = row.sample ?: readsFile.name.replaceFirst(/\.(fastq|fq)(\.gz)?$/, '')
            def gsize = row.genome_size ?: params.genome_size
            def cov = (row.target_coverage ?: params.target_coverage) as double
            tuple([id: id, genome_size: gsize, target_coverage: cov], readsFile)
        }

    def gx_db = file(params.gx_db, type: 'dir', checkIfExists: true)

    METAMDBG_ASSEMBLE(ch_reads)
    FCS_GX_INITIAL(METAMDBG_ASSEMBLE.out.assembly, gx_db, params.tax_id)
    MINIMAP2_MAP(ch_reads.join(FCS_GX_INITIAL.out.clean_fasta))
    SAMTOOLS_RECRUIT(MINIMAP2_MAP.out.sam)

    def ch_branched = SAMTOOLS_RECRUIT.out.reads.branch { meta, _fq ->
        subsample: meta.genome_size && meta.target_coverage > 0
        keep: true
    }
    RASUSA_SUBSET(ch_branched.subsample)
    HIFIASM_ASSEMBLE(ch_branched.keep.mix(RASUSA_SUBSET.out.reads))
    GFATOOLS_GFA2FA(HIFIASM_ASSEMBLE.out.gfa)
    FCS_GX_FINAL(GFATOOLS_GFA2FA.out.fasta, gx_db, params.tax_id)

    if (params.quality_library) {
        if (!params.quality_lineage) error('Parameter --quality_lineage is required when --quality_library is set')
        def ch_stages = METAMDBG_ASSEMBLE.out.assembly
            .map { meta, fa -> tuple([id: "${meta.id}.metamdbg", sample_id: meta.id], fa) }
            .mix(
                FCS_GX_INITIAL.out.clean_fasta.map { meta, fa -> tuple([id: "${meta.id}.fcs_initial", sample_id: meta.id], fa) },
                GFATOOLS_GFA2FA.out.fasta.map { meta, fa -> tuple([id: "${meta.id}.hifiasm", sample_id: meta.id], fa) },
                FCS_GX_FINAL.out.clean_fasta.map { meta, fa -> tuple([id: "${meta.id}.fcs_final", sample_id: meta.id], fa) }
            )
        ASSEMBLY_QC(ch_stages, file(params.quality_library, checkIfExists: true), params.quality_lineage, params.qc_tool)
        def ch_grouped = ASSEMBLY_QC.out.reports
            .map { meta, ortho, quast -> tuple([id: meta.sample_id], ortho, quast) }
            .groupTuple(size: 4)
        MERGE_SAMPLE_QC(ch_grouped, params.qc_tool)
    }

    channel
        .topic('versions')
        .map { f -> f.text }
        .unique()
        .collectFile(name: 'software_versions.yml', storeDir: "${params.outdir}/pipeline_info", sort: true)
}
