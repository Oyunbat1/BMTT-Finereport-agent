set sqlformat csv
set feedback off
set pagesize 50000
spool output/tmb5/probe_duration2.csv
-- ТМБ-5: хугацааг нөхцөлөөс өөрөөс нь авах боломжийг шалгах (зөвхөн SELECT)
-- probe_tmb5_duration.sql-д квот 60%, хөтөлбөр 56% л Excel-тэй таарсан.
-- Нэр дэвшигч: LC_LICENSE_CONDITIONS.PROGRAM_YEARS_END («Норматив хугацаа (Жилээр)»), ENTRY_EDUCATION_LEVEL (элсэгчийн боловсрол)
-- Нэг мөр = нэг нөхцөл (v4-ийн адил одоогийн идэвхтэй тусгай зөвшөөрлийн нөхцөл)
SELECT l.institution_id organization_id, LTRIM(bi.index_code, '0') index_code,
  lc.license_condition_id, lc.education_level, lc.entry_education_level, lc.program_type_id,
  lc.program_years_range_flag, lc.program_years_start, lc.program_years_end, lc.program_duration,
  lc.status, lc.effective_start_date, lc.issued_date, lc.last_updated_date
FROM tvets_data.lc_license_conditions lc
JOIN tvets_data.lc_licenses l
  ON l.license_id = lc.license_id AND l.status = 'A'
 AND SYSDATE BETWEEN l.effective_start_date AND NVL(l.effective_end_date, SYSDATE)
JOIN tvets_data.bs_index bi ON bi.id = lc.education_field_id
 AND bi.status = 'A' AND SYSDATE BETWEEN bi.start_date AND NVL(bi.end_date, SYSDATE)
WHERE SYSDATE BETWEEN lc.effective_start_date AND NVL(lc.effective_end_date, SYSDATE)
ORDER BY 1, 2, lc.education_level, lc.entry_education_level;
prompt ### утгын тархалт
SELECT education_level, entry_education_level, program_years_end, program_duration, COUNT(*) n
FROM tvets_data.lc_license_conditions
WHERE SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
GROUP BY education_level, entry_education_level, program_years_end, program_duration
ORDER BY 1, 2, 3;
spool off
exit
