-- З-ТМБ-6.1 probe №2: ажилласан жилийн өөр эх сурвалж (санхүүгийн M7/M8 маягт, HR түүх), багшийн зэрэг/ур чадварын багана.
-- Зөвхөн SELECT, зөвхөн код/тоо. Ажиллуулах: scripts/run.sh probe_tmb61b.sql → output/tmb61/probe_tmb61b.csv
set sqlformat csv
set feedback off
set pagesize 50000
spool output/tmb61/probe_tmb61b.csv

prompt ### R1 FIN_M7_C_RAW: хичээлийн/санхүүгийн жил, session бүрийн ажилтны хамрагдалт ба жилийн баганын бөглөлт
WITH org AS (
  SELECT DISTINCT organization_id FROM tvets_data.hr_organizations
  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS')),
stf AS (
  SELECT DISTINCT a.person_id FROM tvets_data.hr_assignment a JOIN org o ON o.organization_id = a.legal_entity_id
  WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
    AND a.assignment_status IN ('ACTIVE', 'NEW'))
-- ACTIVE_STATUS-ыг шүүгээгүй: утгыг нь гаргаж байна. Effective нөхцөл тавьсан
SELECT r.financial_year, r.session_code, r.org_group, r.active_status,
       COUNT(*) cnt, COUNT(DISTINCT r.person_id) persons,
       COUNT(DISTINCT CASE WHEN stf.person_id IS NOT NULL THEN r.person_id END) current_staff,
       COUNT(r.work_years) has_work_years, COUNT(r.work_years_as_gov) has_gov_years,
       COUNT(r.m9_work_year) has_sector_year, COUNT(r.m8_continuous_service_years) has_m8_years,
       COUNT(r.m8_benefit_years_code) has_m8_benefit, COUNT(r.m9_education_level) has_m9_edu,
       (SELECT COUNT(*) FROM stf) staff_total
FROM tvets_data.fin_m7_c_raw r
LEFT JOIN stf ON stf.person_id = r.person_id
WHERE SYSDATE BETWEEN r.effective_start_date AND NVL(r.effective_end_date, SYSDATE)
GROUP BY r.financial_year, r.session_code, r.org_group, r.active_status
ORDER BY r.financial_year DESC, cnt DESC;

prompt ### R2 FIN_M7_C_RAW: M8 тэтгэмжийн жил (4/9/14/19/24 дэх жил?) ба WORK_YEARS-ийн хэлбэр
SELECT r.m8_benefit_years_code, r.m8_benefit_years_name, COUNT(*) cnt, COUNT(DISTINCT r.person_id) persons,
       MIN(r.work_years) min_wy, MAX(r.work_years) max_wy, MIN(r.m9_work_year) min_sy, MAX(r.m9_work_year) max_sy
FROM tvets_data.fin_m7_c_raw r
WHERE r.active_status = 'A' AND SYSDATE BETWEEN r.effective_start_date AND NVL(r.effective_end_date, SYSDATE)
GROUP BY r.m8_benefit_years_code, r.m8_benefit_years_name ORDER BY cnt DESC;

prompt ### R3 FIN_M7_C_WORK_EXPERIENCES_RAW: ажлын түүхийн хамрагдалт (санхүүгийн жил бүр)
WITH org AS (
  SELECT DISTINCT organization_id FROM tvets_data.hr_organizations
  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS')),
stf AS (
  SELECT DISTINCT a.person_id FROM tvets_data.hr_assignment a JOIN org o ON o.organization_id = a.legal_entity_id
  WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
    AND a.assignment_status IN ('ACTIVE', 'NEW'))
SELECT w.financial_year, w.is_gov, COUNT(*) cnt, COUNT(DISTINCT w.person_id) persons,
       COUNT(DISTINCT CASE WHEN stf.person_id IS NOT NULL THEN w.person_id END) current_staff,
       COUNT(w.hire_date) has_hire, COUNT(w.work_years) has_years
FROM tvets_data.fin_m7_c_work_experiences_raw w
LEFT JOIN stf ON stf.person_id = w.person_id
WHERE w.active_status = 'A' AND SYSDATE BETWEEN w.effective_start_date AND NVL(w.effective_end_date, SYSDATE)
GROUP BY w.financial_year, w.is_gov ORDER BY w.financial_year DESC, cnt DESC;

prompt ### R4 HR_ASSIGNMENT.ASSIGNMENT_START_DATE-ийн он (probe №1-д ~2,900 мөр 1995–2025 «жил» гарсан = 0001–0031 он)
WITH org AS (
  SELECT DISTINCT organization_id FROM tvets_data.hr_organizations
  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS'))
SELECT EXTRACT(YEAR FROM a.assignment_start_date) start_year,
       COUNT(*) cnt,
       MIN(EXTRACT(YEAR FROM a.effective_start_date)) min_eff_year, MAX(EXTRACT(YEAR FROM a.effective_start_date)) max_eff_year
FROM tvets_data.hr_assignment a JOIN org o ON o.organization_id = a.legal_entity_id
WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
  AND a.assignment_status IN ('ACTIVE', 'NEW')
GROUP BY EXTRACT(YEAR FROM a.assignment_start_date) ORDER BY 1;

prompt ### R5 PER_PERSON_WORKPLACES нийт мөр (probe №1 Q4 хоосон гарсан)
SELECT COUNT(*) total, COUNT(DISTINCT person_id) persons, COUNT(begin_date) has_begin, COUNT(period_years) has_years,
       COUNT(CASE WHEN status = 'A' THEN 1 END) active_rows
FROM tvets_data.per_person_workplaces
-- STATUS-ыг санаатай шүүгээгүй (lint ⚠️ хүлээгдэж буй): хүснэгт хоосон эсэхийг шалгана, идэвхтэйг CASE-аар тусад нь тоолно
WHERE NVL(end_date, SYSDATE) >= DATE '1900-01-01';

prompt ### R6 багшийн зэрэг / ур чадварын лавлахыг (PROFESSIONAL_TEACHING_DEGREE, SKILLS_FOR_TEACHER) хадгалдаг багана
SELECT owner, table_name, column_name, data_type
FROM all_tab_columns
WHERE owner IN ('TVETS_DATA', 'ESIS')
  AND (column_name LIKE '%SKILL%' OR column_name LIKE '%TEACHING_DEGREE%' OR column_name LIKE '%TEACHER_DEGREE%'
       OR column_name LIKE '%TEACHER_LEVEL%' OR column_name LIKE '%PROF_DEGREE%' OR column_name LIKE '%QUALIFICATION_DEGREE%'
       OR column_name LIKE '%HIRE%' OR column_name LIKE '%SERVICE_YEAR%' OR column_name LIKE '%WORK_YEAR%')
ORDER BY owner, table_name, column_name;

spool off
