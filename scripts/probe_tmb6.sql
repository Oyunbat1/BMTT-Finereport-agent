-- ТМБ-6 (ажилтан) бэлтгэл шалгалт. Зөвхөн SELECT, зөвхөн код/тоо (нэр, РД, утас гаргахгүй).
-- Ажиллуулах: scripts/run.sh probe_tmb6.sql  → output/tmb6/probe_tmb6.csv
-- Байгууллагын хүрээ: ТМБ-5-тай ижил (HR_ORGANIZATIONS.MODE_ID), ажил эрхлэлт LEGAL_ENTITY_ID-аар.
set sqlformat csv
set feedback off
set pagesize 50000
spool output/tmb6/probe_tmb6.csv

prompt ### Q0 effective баганууд бөглөгдсөн эсэх (NULL бол SYSDATE нөхцөл бүх мөрийг хасна)
SELECT 'HR_ASSIGNMENT' t, COUNT(*) total, COUNT(effective_start_date) has_start, COUNT(effective_end_date) has_end FROM tvets_data.hr_assignment
UNION ALL SELECT 'PER_PEOPLE', COUNT(*), COUNT(effective_start_date), COUNT(effective_end_date) FROM tvets_data.per_people
UNION ALL SELECT 'PER_PERSON_DISABILITIES', COUNT(*), COUNT(effective_start_date), COUNT(effective_end_date) FROM tvets_data.per_person_disabilities
UNION ALL SELECT 'PER_PERSON_EDUCATION_LEVELS(date_from/to)', COUNT(*), COUNT(date_from), COUNT(date_to) FROM tvets_data.per_person_education_levels;

prompt ### Q1 ажил эрхлэлтийн төрөл, төлөв (ТМБ-ийн байгууллагууд, одоо хүчинтэй)
WITH org AS (
  SELECT DISTINCT organization_id FROM tvets_data.hr_organizations
  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS'))
SELECT a.assignment_type, a.assignment_type_proposed, a.assignment_status, a.payroll_process_status,
       a.primary_flag, a.full_part_time, a.status, COUNT(*) cnt, COUNT(DISTINCT a.person_id) persons
FROM tvets_data.hr_assignment a JOIN org o ON o.organization_id = a.legal_entity_id
WHERE SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
GROUP BY a.assignment_type, a.assignment_type_proposed, a.assignment_status, a.payroll_process_status,
         a.primary_flag, a.full_part_time, a.status
ORDER BY cnt DESC;

prompt ### Q2 JOB_CODE → албан тушаалын нэр, тоо (Excel-ийн 32 албан тушаалтай тулгах гол жагсаалт)
WITH org AS (
  SELECT DISTINCT organization_id FROM tvets_data.hr_organizations
  WHERE status = 'A' AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)
    AND mode_id IN ('VOCATIONAL', 'POLYTECHNIC', 'PROFESSIONAL', 'OTHERS')),
asg AS (
  SELECT a.job_code, a.assignment_type, a.person_id
  FROM tvets_data.hr_assignment a JOIN org o ON o.organization_id = a.legal_entity_id
  WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE))
SELECT s.job_code, s.assignment_type,
       (SELECT MAX(v.lookup_type) FROM tvets_data.bs_lookup_values v WHERE v.lookup_code = s.job_code) lookup_type,
       (SELECT MAX(v.meaning)     FROM tvets_data.bs_lookup_values v WHERE v.lookup_code = s.job_code) meaning,
       COUNT(*) cnt, COUNT(DISTINCT s.person_id) persons
FROM asg s
GROUP BY s.job_code, s.assignment_type
ORDER BY cnt DESC;

prompt ### Q3 нэг байгууллагад олон идэвхтэй ажил эрхлэлттэй хүн (давхар тоолох эрсдэл)
WITH asg AS (
  SELECT a.legal_entity_id, a.person_id, COUNT(*) n
  FROM tvets_data.hr_assignment a
  WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
  GROUP BY a.legal_entity_id, a.person_id)
SELECT n assignments_per_person, COUNT(*) persons FROM asg GROUP BY n ORDER BY n;

prompt ### Q4 хүйс, тэтгэвэр, хөгжлийн бэрхшээл (PER_PEOPLE)
SELECT p.gender_code, p.retirement_flag, p.disability_category, COUNT(*) cnt
FROM tvets_data.per_people p
WHERE SYSDATE BETWEEN p.effective_start_date AND NVL(p.effective_end_date, SYSDATE)
GROUP BY p.gender_code, p.retirement_flag, p.disability_category ORDER BY cnt DESC;

prompt ### Q5 хөгжлийн бэрхшээлийн ангилал/төрлийн лавлах (Харааны, Ярианы, Сонсголын, Хөдөлгөөний, Сэтгэц, Бусад, Хавсарсан)
SELECT lookup_type, lookup_code, meaning FROM tvets_data.bs_lookup_values
WHERE lookup_type IN ('PERSON_DISABILITY_CATEGORY', 'DISABILITY_CATEGORY', 'DISABILITY_INCIDENT_TYPE',
                      'DISABILITY_SICK_TYPE', 'DISABILITY_NATURAL_TYPE', 'PERSON_GENDER')
ORDER BY lookup_type, lookup_code;
SELECT disability_category, disability_type, COUNT(*) cnt FROM tvets_data.per_person_disabilities
GROUP BY disability_category, disability_type ORDER BY cnt DESC;

prompt ### Q6 тэтгэвэр: PER_PEOPLE ба HR_ASSIGNMENT-ийн RETIREMENT_FLAG зөрөх эсэх
SELECT a.retirement_flag asg_flag, p.retirement_flag per_flag, COUNT(*) cnt
FROM tvets_data.hr_assignment a
JOIN tvets_data.per_people p ON p.person_id = a.person_id
 AND SYSDATE BETWEEN p.effective_start_date AND NVL(p.effective_end_date, SYSDATE)
WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
GROUP BY a.retirement_flag, p.retirement_flag ORDER BY cnt DESC;

prompt ### Q7 мэргэжлийн ерөнхий чиглэл (F–O 10 багана) — утга, давхардал, бүртгэлгүй ажилтан
SELECT broad_field_of_education, primary_flag, status, COUNT(*) cnt, COUNT(DISTINCT person_id) persons
FROM tvets_data.per_person_education_levels
GROUP BY broad_field_of_education, primary_flag, status ORDER BY cnt DESC;
SELECT COUNT(DISTINCT a.person_id) employees_without_education
FROM tvets_data.hr_assignment a
WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
  -- STATUS-ыг санаатай шүүгээгүй: дээрх query STATUS-ын утгыг (A/I эсэх) гаргана. Энд «огт бүртгэлгүй» ажилтныг тоолно.
  AND NOT EXISTS (SELECT 1 FROM tvets_data.per_person_education_levels e
                  WHERE e.person_id = a.person_id AND e.broad_field_of_education IS NOT NULL);

prompt ### Q8 дотуур байрын ажилтныг ялгах: дотоод нэгжийн нэр (байгууллагын нэгж, хувь хүн биш)
SELECT d.legal_name department_name, COUNT(*) cnt
FROM tvets_data.hr_assignment a
JOIN tvets_data.hr_organizations d ON d.organization_id = a.department_id
 AND d.status = 'A' AND SYSDATE BETWEEN d.effective_start_date AND NVL(d.effective_end_date, SYSDATE)
WHERE a.status = 'A' AND SYSDATE BETWEEN a.effective_start_date AND NVL(a.effective_end_date, SYSDATE)
  AND (LOWER(d.legal_name) LIKE '%байр%' OR LOWER(a.assignment_name) LIKE '%байр%')
GROUP BY d.legal_name ORDER BY cnt DESC;

spool off
