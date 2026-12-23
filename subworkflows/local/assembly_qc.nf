include { COMPLEASM_RUN } from '../../modules/local/compleasm'
include { BUSCO_RUN } from '../../modules/local/busco'
include { QUAST_RUN } from '../../modules/local/quast'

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
    } else {
        COMPLEASM_RUN(ch_assemblies, library_path, lineage)
        ch_ortholog = COMPLEASM_RUN.out.summary
    }

    emit:
    reports = ch_ortholog.join(QUAST_RUN.out.report)
}
