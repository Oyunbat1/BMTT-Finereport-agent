-- З-ТМБ-6.1 (ажилтан: ажилласан жил, нас, боловсрол, зэрэг) бэлтгэл шалгалт. Зөвхөн SELECT, зөвхөн код/тоо
-- (нэр, РД, төрсөн огноо гаргахгүй — насыг зөвхөн бүлгээр тоолно).
-- Ажиллуулах: scripts/run.sh probe_tmb61.sql  → output/tmb61/probe_tmb61.csv
-- Ажилтны хүрээ: ТМБ-6-тай ижил — ТМБ-ийн 4 төрлийн байгууллагад (HR_ORGANIZATIONS.MODE_ID) идэвхтэй ажил эрхлэлттэй хүн.
set sqlformat csv
set feedback off
set pagesize 50000
spool output/tmb61/probe_tmb61.csv

prompt ### Q0 effective/status баганууд бөглөгдсөн эсэх (NULL бол огнооны нөхцөл бүх мөрийг хасна)
SELECT 'PER_PERSON_SERVICE_YEARS' t, COUNT(*) total, COUNT(person_id) c1, COUNT(period_years) c2, COUNT(service_type_code) c3 FROM tvets_data.per_person_service_years
UNION ALL SELECT 'PER_PERSON_EDUCATION_LEVELS(date_from/date_to/status)', COUNT(*), COUNT(date_from), COUNT(date_to), COUNT(status) FROM tvets_data.per_person_education_levels
UNION ALL SELECT 'PER_PERSON_DEGREES(date_from/date_to/approved)', COUNT(*), COUNT(date_from), COUNT(date_to), COUNT(approved_flag) FROM tvets_data.per_person_degrees
UNION ALL SELECT 'PER_PERSON_RANKS(date_from/date_to/status)', COUNT(*), COUNT(date_from), COUNT(date_to), COUNT(status) FROM tvets_data.per_person_ranks
UNION ALL SELECT 'PER_PERSON_LICENSES(date_from/date_to/status)', COUNT(*), COUNT(date_from), COUNT(date_to), COUNT(status) FROM tvets_data.per_person_licenses
UNION ALL SELECT 'TVETS_INSTRUCTORS(eff_start/eff_end/status)', COUNT(*), COUNT(effective_start_date), COUNT(effective_end_date), COUNT(status) FROM tvets_data.tvets_instructors;

prompt ### Q1 ажилласан жил (PER_PERSON_SERVICE_YEARS): төрөл бүрийн бичлэг, ажилтны хамрагдалт, нэг хүнд олон мөр эсэх
WITH org AS (
  SELECT DISTINCT organization_id FROM tvets_data.hr_organizations
  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS')),
stf AS (
  SELECT DISTINCT a.person_id FROM tvets_data.hr_assignment a JOIN org o ON o.organization_id = a.legal_entity_id
  WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
    AND a.assignment_status IN ('ACTIVE', 'NEW'))
SELECT s.service_type_code, s.service_type_name, COUNT(*) cnt, COUNT(DISTINCT s.person_id) persons,
       MIN(s.period_years) min_y, MAX(s.period_years) max_y, MAX(s.last_update_date) last_upd,
       (SELECT COUNT(*) FROM stf) staff_total
FROM tvets_data.per_person_service_years s JOIN stf ON stf.person_id = s.person_id
GROUP BY s.service_type_code, s.service_type_name ORDER BY cnt DESC;

prompt ### Q2 ажилласан жилийн тархалт (ажилтнууд, төрөл × жил) — Excel мөр 1–14-ийн бүлэглэлтэй тулгах
WITH org AS (
  SELECT DISTINCT organization_id FROM tvets_data.hr_organizations
  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS')),
stf AS (
  SELECT DISTINCT a.person_id FROM tvets_data.hr_assignment a JOIN org o ON o.organization_id = a.legal_entity_id
  WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
    AND a.assignment_status IN ('ACTIVE', 'NEW'))
SELECT s.service_type_code, s.period_years, COUNT(DISTINCT s.person_id) persons
FROM tvets_data.per_person_service_years s JOIN stf ON stf.person_id = s.person_id
GROUP BY s.service_type_code, s.period_years ORDER BY s.service_type_code, s.period_years;

prompt ### Q3 тухайн албан тушаалд ажилласан жил — нэр дэвшигч эх сурвалж: HR_ASSIGNMENT.ASSIGNMENT_START_DATE (жилээр)
WITH org AS (
  SELECT DISTINCT organization_id FROM tvets_data.hr_organizations
  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS'))
SELECT FLOOR(MONTHS_BETWEEN(SYSDATE, a.assignment_start_date) / 12) years_in_position,
       COUNT(*) cnt, COUNT(DISTINCT a.person_id) persons
FROM tvets_data.hr_assignment a JOIN org o ON o.organization_id = a.legal_entity_id
WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
  AND a.assignment_status IN ('ACTIVE', 'NEW')
GROUP BY FLOOR(MONTHS_BETWEEN(SYSDATE, a.assignment_start_date) / 12) ORDER BY 1;

prompt ### Q4 тухайн албан тушаалд ажилласан жил — нэр дэвшигч 2: PER_PERSON_WORKPLACES-ийн флагууд (бөглөлт)
WITH org AS (
  SELECT DISTINCT organization_id FROM tvets_data.hr_organizations
  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS')),
stf AS (
  SELECT DISTINCT a.person_id FROM tvets_data.hr_assignment a JOIN org o ON o.organization_id = a.legal_entity_id
  WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
    AND a.assignment_status IN ('ACTIVE', 'NEW'))
-- STATUS-ыг шүүгээгүй: STATUS-ын утгыг өөрийг нь гаргаж байна
SELECT w.status, w.current_job_flag, w.is_similar_position, w.is_tvets_sector, w.is_education_sector, w.is_company,
       COUNT(*) cnt, COUNT(DISTINCT w.person_id) persons, COUNT(w.period_years) has_years, COUNT(w.begin_date) has_begin
FROM tvets_data.per_person_workplaces w JOIN stf ON stf.person_id = w.person_id
WHERE w.end_date IS NULL OR w.end_date > SYSDATE   -- одоогийн ажлын газар (STATUS-ыг доор утгаар нь гаргана)
GROUP BY w.status, w.current_job_flag, w.is_similar_position, w.is_tvets_sector, w.is_education_sector, w.is_company
ORDER BY cnt DESC;

prompt ### Q5 насны бүлэг (Excel мөр 23–34) — төрсөн огноо бөглөгдсөн эсэх, бүлгээр (огноо өөрийг нь гаргахгүй)
WITH org AS (
  SELECT DISTINCT organization_id FROM tvets_data.hr_organizations
  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS')),
stf AS (
  SELECT DISTINCT a.person_id FROM tvets_data.hr_assignment a JOIN org o ON o.organization_id = a.legal_entity_id
  WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
    AND a.assignment_status IN ('ACTIVE', 'NEW')),
age AS (
  SELECT p.person_id, FLOOR(MONTHS_BETWEEN(SYSDATE, p.date_of_birth) / 12) y
  FROM tvets_data.per_people p JOIN stf ON stf.person_id = p.person_id
  WHERE SYSDATE BETWEEN p.effective_start_date AND NVL(p.effective_end_date, SYSDATE))
SELECT CASE WHEN y IS NULL THEN 'NULL' WHEN y < 18 OR y > 90 THEN 'ХОГ(<18,>90)'
            WHEN y < 25 THEN '<25' WHEN y >= 70 THEN '70+'
            ELSE TO_CHAR(TRUNC(y / 5) * 5) || '-' || TO_CHAR(TRUNC(y / 5) * 5 + 4) END age_group,
       COUNT(*) cnt, COUNT(DISTINCT person_id) persons
FROM age GROUP BY CASE WHEN y IS NULL THEN 'NULL' WHEN y < 18 OR y > 90 THEN 'ХОГ(<18,>90)'
            WHEN y < 25 THEN '<25' WHEN y >= 70 THEN '70+'
            ELSE TO_CHAR(TRUNC(y / 5) * 5) || '-' || TO_CHAR(TRUNC(y / 5) * 5 + 4) END
ORDER BY 1;

prompt ### Q6 боловсролын түвшин (Excel мөр 35–42: Доктор … Суурь, Бусад) — код, лавлах, бөглөлт
WITH org AS (
  SELECT DISTINCT organization_id FROM tvets_data.hr_organizations
  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS')),
stf AS (
  SELECT DISTINCT a.person_id FROM tvets_data.hr_assignment a JOIN org o ON o.organization_id = a.legal_entity_id
  WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
    AND a.assignment_status IN ('ACTIVE', 'NEW'))
-- STATUS-ыг шүүгээгүй: STATUS-ын утгыг өөрийг нь гаргаж байна
SELECT e.education_level, e.degree_level, e.degree, e.status, e.primary_flag, e.completed_flag,
       (SELECT MAX(v.meaning) FROM tvets_data.bs_lookup_values v
         WHERE v.lookup_type = 'EDUCATION_LEVEL' AND v.lookup_code = e.education_level) edu_meaning,
       COUNT(*) cnt, COUNT(DISTINCT e.person_id) persons
FROM tvets_data.per_person_education_levels e JOIN stf ON stf.person_id = e.person_id
GROUP BY e.education_level, e.degree_level, e.degree, e.status, e.primary_flag, e.completed_flag
ORDER BY cnt DESC;
SELECT COUNT(*) staff_total,
       COUNT(CASE WHEN EXISTS (SELECT 1 FROM tvets_data.per_person_education_levels e WHERE e.person_id = s.person_id) THEN 1 END) staff_with_education
FROM (SELECT DISTINCT a.person_id FROM tvets_data.hr_assignment a
      WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
        AND a.assignment_status IN ('ACTIVE', 'NEW')
        AND a.legal_entity_id IN (SELECT organization_id FROM tvets_data.hr_organizations
                                  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
                                    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS'))) s;

prompt ### Q7 мэргэжлийн ерөнхий чиглэл (мөр 67–77): FIELD_OF_EDUCATION / PROGRAM_INDEX-ийн хэлбэр — ISCED-F кодын эхний 2 орон = 10 ерөнхий чиглэл эсэх
WITH org AS (
  SELECT DISTINCT organization_id FROM tvets_data.hr_organizations
  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS')),
stf AS (
  SELECT DISTINCT a.person_id FROM tvets_data.hr_assignment a JOIN org o ON o.organization_id = a.legal_entity_id
  WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
    AND a.assignment_status IN ('ACTIVE', 'NEW'))
-- STATUS-ыг шүүгээгүй: бөглөлтийн хэлбэрийг л харж байна
SELECT 'FIELD_OF_EDUCATION' col, SUBSTR(e.field_of_education, 1, 2) prefix2, LENGTH(e.field_of_education) len,
       COUNT(*) cnt, COUNT(DISTINCT e.person_id) persons
FROM tvets_data.per_person_education_levels e JOIN stf ON stf.person_id = e.person_id
GROUP BY SUBSTR(e.field_of_education, 1, 2), LENGTH(e.field_of_education)
UNION ALL
SELECT 'PROGRAM_INDEX', SUBSTR(e.program_index, 1, 2), LENGTH(e.program_index), COUNT(*), COUNT(DISTINCT e.person_id)
FROM tvets_data.per_person_education_levels e JOIN stf ON stf.person_id = e.person_id
GROUP BY SUBSTR(e.program_index, 1, 2), LENGTH(e.program_index)
ORDER BY 1, 4 DESC;

prompt ### Q8 мэргэжлийн/боловсролын зэрэг (PER_PERSON_DEGREES): DEGREE_LEVEL, DEGREE + лавлах — «Зөвлөх/Тэргүүлэх/Заах аргач» энд байгаа эсэх
WITH org AS (
  SELECT DISTINCT organization_id FROM tvets_data.hr_organizations
  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS')),
stf AS (
  SELECT DISTINCT a.person_id FROM tvets_data.hr_assignment a JOIN org o ON o.organization_id = a.legal_entity_id
  WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
    AND a.assignment_status IN ('ACTIVE', 'NEW'))
SELECT d.degree_level, d.degree, d.approved_flag,
       (SELECT MAX(v.meaning) FROM tvets_data.bs_lookup_values v WHERE v.lookup_type = 'DEGREE_LEVEL' AND v.lookup_code = d.degree_level) level_meaning,
       (SELECT MAX(v.meaning) FROM tvets_data.bs_lookup_values v WHERE v.lookup_type = 'DEGREE_TYPE' AND v.lookup_code = d.degree) degree_meaning,
       COUNT(*) cnt, COUNT(DISTINCT d.person_id) persons
FROM tvets_data.per_person_degrees d JOIN stf ON stf.person_id = d.person_id
GROUP BY d.degree_level, d.degree, d.approved_flag ORDER BY cnt DESC;

prompt ### Q9 цол (PER_PERSON_RANKS → PER_RANKS_TL): багшийн мэргэжлийн зэрэг / ур чадварын түвшин энд байгаа эсэх
WITH org AS (
  SELECT DISTINCT organization_id FROM tvets_data.hr_organizations
  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS')),
stf AS (
  SELECT DISTINCT a.person_id FROM tvets_data.hr_assignment a JOIN org o ON o.organization_id = a.legal_entity_id
  WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
    AND a.assignment_status IN ('ACTIVE', 'NEW'))
-- STATUS-ыг шүүгээгүй: STATUS-ын утгыг өөрийг нь гаргаж байна
SELECT r.rank_id, rk.rank_code, rk.rank_category_id, rk.rank_type_id, r.status,
       (SELECT MAX(t.name) FROM tvets_data.per_ranks_tl t WHERE t.rank_id = r.rank_id
          AND SYSDATE BETWEEN t.effective_start_date AND NVL(t.effective_end_date, SYSDATE)) rank_name,
       COUNT(*) cnt, COUNT(DISTINCT r.person_id) persons
FROM tvets_data.per_person_ranks r JOIN stf ON stf.person_id = r.person_id
LEFT JOIN tvets_data.per_ranks rk ON rk.rank_id = r.rank_id
 AND rk.status = 'A' AND SYSDATE BETWEEN rk.effective_start_date AND NVL(rk.effective_end_date, SYSDATE)
GROUP BY r.rank_id, rk.rank_code, rk.rank_category_id, rk.rank_type_id, r.status ORDER BY cnt DESC;

prompt ### Q10 лиценз/эрх (PER_PERSON_LICENSES): «Багшлах эрхтэй багш» (мөр 44)
WITH org AS (
  SELECT DISTINCT organization_id FROM tvets_data.hr_organizations
  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS')),
stf AS (
  SELECT DISTINCT a.person_id FROM tvets_data.hr_assignment a JOIN org o ON o.organization_id = a.legal_entity_id
  WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
    AND a.assignment_status IN ('ACTIVE', 'NEW'))
-- STATUS-ыг шүүгээгүй: STATUS-ын утгыг өөрийг нь гаргаж байна
SELECT l.license_category_id, l.license_type_id, l.status, l.unlimited_flag,
       (SELECT MAX(t.name) FROM tvets_data.per_license_categories_tl t WHERE t.license_category_id = l.license_category_id
          AND SYSDATE BETWEEN t.effective_start_date AND NVL(t.effective_end_date, SYSDATE)) category_name,
       (SELECT MAX(t.name) FROM tvets_data.per_license_types_tl t WHERE t.license_type_id = l.license_type_id
          AND SYSDATE BETWEEN t.effective_start_date AND NVL(t.effective_end_date, SYSDATE)) type_name,
       COUNT(*) cnt, COUNT(DISTINCT l.person_id) persons
FROM tvets_data.per_person_licenses l JOIN stf ON stf.person_id = l.person_id
GROUP BY l.license_category_id, l.license_type_id, l.status, l.unlimited_flag ORDER BY cnt DESC;

prompt ### Q11 багшийн төрөл (TVETS_INSTRUCTORS → TVETS_INSTRUCTOR_TYPES): «Мастер/Ахлах/Багш/Дадлагажигч» (мөр 49–53) эсэх
SELECT t.instructor_type_id, t.instructor_type_code, t.instructor_type_name, t.status type_status,
       i.status, i.advisor_flag, i.instructor_availability,
       COUNT(*) cnt, COUNT(DISTINCT i.person_id) persons
FROM tvets_data.tvets_instructors i
LEFT JOIN tvets_data.tvets_instructor_types t ON t.instructor_type_id = i.instructor_type_id
 AND SYSDATE BETWEEN t.effective_start_date AND NVL(t.effective_end_date, SYSDATE)   -- STATUS-ыг утгаар нь гаргана
-- STATUS-ыг шүүгээгүй: STATUS-ын утгыг өөрийг нь гаргаж байна
WHERE SYSDATE BETWEEN i.effective_start_date AND NVL(i.effective_end_date, SYSDATE)
GROUP BY t.instructor_type_id, t.instructor_type_code, t.instructor_type_name, t.status,
         i.status, i.advisor_flag, i.instructor_availability
ORDER BY cnt DESC;

prompt ### Q12 Excel-ийн ангиллын нэр аль лавлахад байгаа вэ (BS_LOOKUP_VALUES + PER_RANKS_TL)
SELECT 'BS_LOOKUP_VALUES' src, lookup_type, lookup_code, meaning FROM tvets_data.bs_lookup_values
WHERE meaning IN ('Зөвлөх', 'Зөвлөх багш', 'Тэргүүлэх', 'Тэргүүлэх багш', 'Заах аргач', 'Заах аргач багш',
                  'Мастер багш', 'Ахлах багш', 'Багш', 'Дадлагажигч багш', 'Доктор', 'Магистр', 'Бакалавр',
                  'Диплом', 'Бүрэн дунд', 'Суурь', 'Бүрэн дунд боловсрол', 'Суурь боловсрол')
   OR LOWER(meaning) LIKE '%аргач%' OR LOWER(meaning) LIKE '%дадлагажигч%' OR LOWER(meaning) LIKE '%мастер багш%'
UNION ALL
SELECT 'PER_RANKS_TL', TO_CHAR(rank_id), language, name FROM tvets_data.per_ranks_tl
WHERE SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
  AND (LOWER(name) LIKE '%зөвлөх%' OR LOWER(name) LIKE '%тэргүүлэх%' OR LOWER(name) LIKE '%аргач%'
   OR LOWER(name) LIKE '%мастер%' OR LOWER(name) LIKE '%ахлах багш%' OR LOWER(name) LIKE '%дадлагажигч%')
ORDER BY 1, 2, 3;

spool off
