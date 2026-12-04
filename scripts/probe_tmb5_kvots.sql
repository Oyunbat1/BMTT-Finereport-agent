-- ТМБ-5: LC_ENROLLMENT_KVOTS (нөхцөл × хугацаа × элсэлтийн жил) Excel-тэй таарах эсэх. Зөвхөн SELECT, тоо/код.
set sqlformat csv
set feedback off
set pagesize 50000
spool output/tmb5/probe_kvots.csv
prompt ### K1 by enrollment year x level x duration
SELECT k.enrollment_year_id, ay.meaning year_name, k.education_level, k.program_duration, k.kvot_status, k.i_status,
       COUNT(*) cnt, COUNT(DISTINCT k.institution_id) orgs,
       COUNT(DISTINCT k.institution_id || '-' || k.education_field_id || '-' || k.education_level || '-' || k.program_duration) uniq_cells
FROM tvets_data.lc_enrollment_kvots k
LEFT JOIN tvets_data.bs_lookup_values ay ON ay.lookup_type = 'ACADEMIC_YEAR_OF_ADMISSION' AND ay.id = k.enrollment_year_id
GROUP BY k.enrollment_year_id, ay.meaning, k.education_level, k.program_duration, k.kvot_status, k.i_status
ORDER BY 1, 3, 4;
prompt ### K2 Bayan-Ulgii MBS (9003738) index x duration by year
SELECT k.enrollment_year_id, LTRIM(bi.index_code,'0') index_code, k.education_level, k.program_duration, k.kvot_status, k.i_status, COUNT(*) cnt
FROM tvets_data.lc_enrollment_kvots k JOIN tvets_data.bs_index bi ON bi.id = k.education_field_id
WHERE k.institution_id = 9003738
GROUP BY k.enrollment_year_id, LTRIM(bi.index_code,'0'), k.education_level, k.program_duration, k.kvot_status, k.i_status
ORDER BY 1, 2, 4;
spool off
exit
