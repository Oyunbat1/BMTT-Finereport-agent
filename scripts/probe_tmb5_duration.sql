set sqlformat csv
set feedback off
set pagesize 50000
spool output/tmb5/probe_duration.csv
-- ТМБ-5: Excel-ийн 1 / 1.5 / 3 жилийн задаргаа аль эх сурвалжаас ирснийг тодорхойлох (зөвхөн SELECT)
-- Сургууль × индекс × түвшин бүрт хугацааг 3 эх сурвалжаас: KV = батлагдсан квот (одоогийн v4),
-- PA = сургалтын хөтөлбөр PROGRAM_STATUS='ACTIVE', PR = бүх идэвхтэй хөтөлбөр (status A, effective)
-- Үр дүнг scripts/compare_tmb5_excel.py-ийн өгөгдөлтэй python-оор тулгана
WITH kv AS (
  SELECT institution_id, education_field_id, education_level,
    MAX(CASE WHEN program_duration = 1   THEN 1 ELSE 0 END) d1,
    MAX(CASE WHEN program_duration = 1.5 THEN 1 ELSE 0 END) d15,
    MAX(CASE WHEN program_duration = 3   THEN 1 ELSE 0 END) d3
  FROM tvets_data.lc_enrollment_kvots
  WHERE kvot_status = 'APPROVED' AND i_status = 'A'          -- effective огноо NULL тул SYSDATE нөхцөлгүй
  GROUP BY institution_id, education_field_id, education_level
),
pr AS (
  SELECT institution_id, education_field_id, education_level,
    MAX(CASE WHEN program_duration = 1   THEN 1 ELSE 0 END) d1,
    MAX(CASE WHEN program_duration = 1.5 THEN 1 ELSE 0 END) d15,
    MAX(CASE WHEN program_duration = 3   THEN 1 ELSE 0 END) d3,
    MAX(CASE WHEN program_status = 'ACTIVE' AND program_duration = 1   THEN 1 ELSE 0 END) a1,
    MAX(CASE WHEN program_status = 'ACTIVE' AND program_duration = 1.5 THEN 1 ELSE 0 END) a15,
    MAX(CASE WHEN program_status = 'ACTIVE' AND program_duration = 3   THEN 1 ELSE 0 END) a3
  FROM tvets_data.tvets_programs
  WHERE status = 'A'
    AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
  GROUP BY institution_id, education_field_id, education_level
),
cond AS (                                                     -- v4-ийн адил одоогийн идэвхтэй нөхцөл
  SELECT DISTINCT l.institution_id, lc.education_field_id, lc.education_level
  FROM tvets_data.lc_license_conditions lc
  JOIN tvets_data.lc_licenses l
    ON l.license_id = lc.license_id AND l.status = 'A'
   AND SYSDATE BETWEEN l.effective_start_date AND NVL(l.effective_end_date, SYSDATE)
  WHERE SYSDATE BETWEEN lc.effective_start_date AND NVL(lc.effective_end_date, SYSDATE)
)
SELECT c.institution_id organization_id, LTRIM(bi.index_code, '0') index_code, c.education_level,
  kv.d1 kv_1, kv.d15 kv_15, kv.d3 kv_3,
  pr.d1 pr_1, pr.d15 pr_15, pr.d3 pr_3,
  pr.a1 pa_1, pr.a15 pa_15, pr.a3 pa_3
FROM cond c
JOIN tvets_data.bs_index bi ON bi.id = c.education_field_id
LEFT JOIN kv ON kv.institution_id = c.institution_id AND kv.education_field_id = c.education_field_id AND kv.education_level = c.education_level
LEFT JOIN pr ON pr.institution_id = c.institution_id AND pr.education_field_id = c.education_field_id AND pr.education_level = c.education_level
ORDER BY 1, 2, 3;
spool off
exit
