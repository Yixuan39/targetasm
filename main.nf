#!/usr/bin/env nextflow
nextflow.enable.dsl = 2

include {
    METAMDBG_ASSEMBLE
    FCS_GX_CLEAN as FCS_GX_INITIAL
    FCS_GX_CLEAN as FCS_GX_FINAL
    MINIMAP2_MAP
    SAMTOOLS_RECRUIT
    RASUSA_SUBSET
    HIFIASM_ASSEMBLE
    GFATOOLS_GFA2FA
} from './modules/assembly'

include {
    ASSEMBLY_QC
    MERGE_SAMPLE_QC
    MERGE_QC_TABLE
} from './modules/qc'

def parseGenomeSize(value, String label) {
    if (value == null || value == false || value.toString().trim() == '') {
        return null
    }
    def raw = value.toString().trim()
    def m = (raw =~ /^([0-9]+(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?)\s*([kKmMgG][bB]?)?$/)
    if (m.matches()) {
        try {
            BigDecimal num = new BigDecimal(m.group(1))
            def unit = m.group(2)?.toLowerCase() ?: ''
            BigDecimal mult = unit.startsWith('g') ? 1e9G
                : unit.startsWith('m') ? 1e6G
                : unit.startsWith('k') ? 1e3G
                : 1G
            long bases = (num * mult).setScale(0, java.math.RoundingMode.HALF_UP).longValueExact()
            if (bases > 0) {
                return bases
            }
        }
        catch (Exception _e) {
            // handled below
        }
    }
    error("${label} must be a positive genome size in bp or with k/m/g suffix (e.g. 90m, 80M, 25m, or 90000000)")
}

def formatHifiasmSize(Long bases) {
    if (bases == null) {
        return null
    }
    if (bases % 1000000000L == 0L) {
        return "${bases.intdiv(1000000000L)}g"
    }
    if (bases % 1000000L == 0L) {
        return "${bases.intdiv(1000000L)}m"
    }
    return "${Math.max(1L, Math.round(bases / 1000.0d))}k"
}

def parseTargetCoverage(value, String label) {
    if (value == null || value == false || value.toString().trim() == '') {
        return 0.0d
    }
    try {
        double cov = value.toString().trim().toBigDecimal().doubleValue()
        if (cov >= 0.0d && !Double.isInfinite(cov) && !Double.isNaN(cov)) {
            return cov
        }
    }
    catch (Exception _e) {
        // handled below
    }
    error("${label} must be a non-negative target sequencing coverage (e.g. 60, or 0 to disable downsampling)")
}

def stripFastqExt(String filename) {
    return filename.replaceFirst(/\.(fastq|fq)(\.gz)?$/, '')
}

def resolveGxDb(gxDbParam) {
    if (!gxDbParam) {
        error("Parameter --gx_db is required (directory containing FCS-GX all.gxi / all.gxs files)")
    }
    def candidate = file(gxDbParam)
    if (candidate.isDirectory()) {
        return candidate
    }
    def gxi = file("${gxDbParam}.gxi")
    if (gxi.exists()) {
        return gxi.parent
    }
    error("FCS-GX database not found at '${gxDbParam}'. Pass the directory containing all.gxi/all.gxs (or its '/path/to/all' prefix).")
}

def loadSamples() {
    if (!params.input) {
        error("Supply --input <samplesheet.csv> (CSV/TSV with 'reads' and optional 'sample', 'genome_size', 'target_coverage')")
    }
    def defaultGenomeSize = parseGenomeSize(params.genome_size, '--genome_size')
    def defaultCoverage = parseTargetCoverage(params.target_coverage, '--target_coverage')

    def sheet = file(params.input, checkIfExists: true)
    def sep = sheet.name.toLowerCase().endsWith('.tsv') ? '\t' : ','
    def lines = sheet.readLines().findAll { line -> line.trim() && !line.trim().startsWith('#') }
    if (lines.size() < 2) {
        error("Samplesheet '${params.input}' must contain a header and at least one sample row")
    }
    def header = lines[0].split(sep, -1).collect { col -> col.trim() }
    if (!header.contains('reads')) {
        error("Samplesheet '${params.input}' must include a 'reads' column (optional columns: 'sample', 'genome_size', 'target_coverage')")
    }
    def samples = lines.drop(1).collect { line ->
        def cols = line.split(sep, -1).collect { col -> col.trim() }
        def row = [header, cols].transpose().collectEntries { pair -> [(pair[0]): pair[1]] }
        if (!row.reads) {
            error("Samplesheet '${params.input}' has a row with an empty 'reads' path")
        }
        def readsFile = file(row.reads, checkIfExists: true)
        def id = row.sample ?: stripFastqExt(readsFile.name)
        if (!(id ==~ /[A-Za-z0-9][A-Za-z0-9_.-]*/)) {
            error("Sample name '${id}' must start with an alphanumeric character and contain only [A-Za-z0-9_.-]")
        }
        def gsize = row.genome_size ? parseGenomeSize(row.genome_size, "genome_size for ${id}") : defaultGenomeSize
        def cov = (header.contains('target_coverage') && row.target_coverage != '')
            ? parseTargetCoverage(row.target_coverage, "target_coverage for ${id}")
            : defaultCoverage
        Long bases = (gsize != null && cov > 0.0d) ? Math.round(gsize * cov) : null
        String hgSize = formatHifiasmSize(gsize)
        tuple([id: id, genome_size: gsize, hg_size: hgSize, target_bases: bases], readsFile)
    }
    def dups = samples.countBy { meta, _r -> meta.id }.findAll { _id, n -> n > 1 }.keySet()
    if (dups) {
        error("Duplicate sample names in '${params.input}': ${dups.join(', ')}")
    }
    return samples
}

def validateQcParams(boolean required) {
    if (!(params.qc_tool in ['compleasm', 'busco'])) {
        error("Parameter --qc_tool must be 'compleasm' or 'busco' (got '${params.qc_tool}')")
    }
    if (required || params.quality_library) {
        if (!params.quality_library) {
            error("Parameter --quality_library is required for QC")
        }
        if (!params.quality_lineage) {
            error("Parameter --quality_lineage is required when --quality_library is provided")
        }
        return file(params.quality_library, checkIfExists: true)
    }
    return null
}

workflow QC {
    if (!params.fasta) {
        error("Parameter --fasta is required for standalone FASTA QC")
    }
    def quality_lib = validateQcParams(true)
    def ch_fastas = channel
        .fromPath(params.fasta, checkIfExists: true)
        .map { fa ->
            def sample = fa.name.replaceFirst(/\.(fa|fna|fasta)(\.gz)?$/, '')
            tuple([id: sample, sample_id: sample, stage: sample], fa)
        }

    ASSEMBLY_QC(ch_fastas, quality_lib, params.quality_lineage, params.qc_tool)
    MERGE_QC_TABLE(ASSEMBLY_QC.out.metrics.map { _meta, csv_file -> csv_file }.collect())
}

workflow {
    if (params.help) {
        log.info """
targetasm — Reference-independent target eukaryotic genome assembly from mixed HiFi reads

Usage (target genome assembly via samplesheet):
  nextflow run Yixuan39/targetasm -r 0.1.0 -profile <singularity|apptainer|docker|conda> \\
    --input samplesheet.csv \\
    --gx_db <fcs-gx-db-dir> \\
    --tax_id <ncbi_tax_id> \\
    --outdir results

Standalone FASTA quality table (--fasta):
  nextflow run Yixuan39/targetasm -r 0.1.0 -profile <singularity|apptainer|docker|conda> \\
    --fasta '/path/to/*.fasta.gz' \\
    --quality_library /path/to/lineage_db \\
    --quality_lineage <lineage> \\
    --qc_tool compleasm \\
    --output quality.tsv

Key parameters:
  --input              CSV/TSV samplesheet with 'reads' and optional 'sample', 'genome_size', 'target_coverage'.
  --gx_db              NCBI FCS-GX database directory (or '/path/to/all' prefix; stage on /dev/shm or local NVMe).
  --tax_id             NCBI taxonomy ID of target organism or clade for FCS-GX.
  --genome_size        Expected haploid genome size (e.g. 90m, 80m, 25m) when omitted from samplesheet; informs both rasusa downsampling and hifiasm --hg-size.
  --target_coverage    Target sequencing depth for rasusa subsampling when genome_size is set (default: ${params.target_coverage}; set 0 to disable downsampling).
  --rasusa_seed        Random seed for deterministic rasusa subsampling (default: ${params.rasusa_seed}).
  --hifiasm_option     Extra options passed to hifiasm alongside --primary (default: '${params.hifiasm_option}').
  --threads            Maximum CPUs per multi-threaded task (default: ${params.threads}).
  --keep_intermediates Publish intermediate drafts and recruited reads (default: ${params.keep_intermediates}).
  --quality_library    Local Compleasm or BUSCO download directory to enable 4-stage QC.
  --quality_lineage    Lineage dataset name (e.g. stramenopiles or stramenopiles_odb12).
  --qc_tool            Ortholog QC engine: 'compleasm' (default) or 'busco'.
  --fasta              Input FASTA glob/path for standalone QC table mode (mutually exclusive with --input).
  --output             Output TSV path for standalone --fasta QC mode (default: '${params.output}').
  --outdir             Output directory (default: '${params.outdir}').
""".stripIndent()
        System.exit(0)
    }

    if (params.fasta) {
        if (params.input) {
            error("Supply either --input (target assembly samplesheet) or --fasta (standalone FASTA QC), not both")
        }
        QC()
    } else {
        if (params.tax_id == null || params.tax_id.toString().trim() == '') {
            error("Parameter --tax_id is required for FCS-GX")
        }
        def ch_reads = channel.fromList(loadSamples())
        def gx_db = resolveGxDb(params.gx_db)
        def quality_lib = validateQcParams(false)

        METAMDBG_ASSEMBLE(ch_reads)
        FCS_GX_INITIAL(METAMDBG_ASSEMBLE.out.assembly, gx_db, params.tax_id, 'fcs_initial', false)

        def ch_map_in = ch_reads
            .join(FCS_GX_INITIAL.out.clean_fasta, failOnDuplicate: true, failOnMismatch: true)
        MINIMAP2_MAP(ch_map_in)
        SAMTOOLS_RECRUIT(MINIMAP2_MAP.out.sam)

        def ch_branched = SAMTOOLS_RECRUIT.out.reads.branch { meta, _fq ->
            subsample: meta.target_bases != null
            keep: true
        }
        RASUSA_SUBSET(ch_branched.subsample, params.rasusa_seed)
        def ch_for_hifiasm = ch_branched.keep.mix(RASUSA_SUBSET.out.reads)

        HIFIASM_ASSEMBLE(ch_for_hifiasm)
        GFATOOLS_GFA2FA(HIFIASM_ASSEMBLE.out.gfa)
        FCS_GX_FINAL(GFATOOLS_GFA2FA.out.fasta, gx_db, params.tax_id, 'fcs_final', true)

        def ch_versions = METAMDBG_ASSEMBLE.out.versions
            .mix(
                FCS_GX_INITIAL.out.versions,
                MINIMAP2_MAP.out.versions,
                SAMTOOLS_RECRUIT.out.versions,
                RASUSA_SUBSET.out.versions,
                HIFIASM_ASSEMBLE.out.versions,
                GFATOOLS_GFA2FA.out.versions
            )

        if (quality_lib) {
            def ch_stages = METAMDBG_ASSEMBLE.out.assembly
                .map { meta, fa -> tuple([id: "${meta.id}.metamdbg", sample_id: meta.id, stage: 'metamdbg'], fa) }
                .mix(
                    FCS_GX_INITIAL.out.clean_fasta.map { meta, fa -> tuple([id: "${meta.id}.fcs_initial", sample_id: meta.id, stage: 'fcs_initial'], fa) },
                    GFATOOLS_GFA2FA.out.fasta.map { meta, fa -> tuple([id: "${meta.id}.hifiasm", sample_id: meta.id, stage: 'hifiasm'], fa) },
                    FCS_GX_FINAL.out.clean_fasta.map { meta, fa -> tuple([id: "${meta.id}.fcs_final", sample_id: meta.id, stage: 'fcs_final'], fa) }
                )
            ASSEMBLY_QC(ch_stages, quality_lib, params.quality_lineage, params.qc_tool)
            MERGE_SAMPLE_QC(
                ASSEMBLY_QC.out.metrics
                    .map { meta, csv_file -> tuple(meta.sample_id, csv_file) }
                    .groupTuple(size: 4)
            )
            ch_versions = ch_versions.mix(ASSEMBLY_QC.out.versions)
        }

        ch_versions
            .unique()
            .collectFile(name: 'software_versions.tsv', storeDir: "${params.outdir}/pipeline_info", sort: true, newLine: true)
    }
}
