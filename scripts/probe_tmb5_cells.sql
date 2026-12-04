-- ТМБ-5: Excel-тэй нүд бүрээр тулгах түүхий жагсаалт (сургууль × индекс × түвшин × хугацаа × жил). Зөвхөн код/тоо.
set sqlformat csv
set feedback off
set pagesize 50000
spool output/tmb5/probe_cells.csv
SELECT k.institution_id, LTRIM(bi.index_code,'0') index_code, k.education_level, k.program_duration,
       ay.meaning year_name, k.i_status
FROM tvets_data.lc_enrollment_kvots k
JOIN tvets_data.bs_index bi ON bi.id = k.education_field_id
LEFT JOIN tvets_data.bs_lookup_values ay ON ay.lookup_type = 'ACADEMIC_YEAR_OF_ADMISSION' AND ay.id = k.enrollment_year_id
WHERE k.kvot_status = 'APPROVED'
ORDER BY 1, 2, 4, 5;
spool off
exit
