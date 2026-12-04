set sqlformat csv
set feedback off
set pagesize 50000
spool output/tmb5/test_v3.csv
prompt ### T1 totals
SELECT COUNT(*) rows_, COUNT(DISTINCT organization_id) orgs, SUM(prev_all) prev_all, SUM(prev_tech) prev_tech, SUM(prev_tech_15) pt15, SUM(prev_tech_3) pt3, SUM(prev_prof) prev_prof, SUM(prev_prof_1) pp1, SUM(prev_prof_3) pp3, SUM(new_all) new_all, SUM(rem_all) rem_all, SUM(tot_all) tot_all, SUM(shift_day) day_, SUM(shift_hosmog) hosmog FROM (
WITH prm AS (
  SELECT TO_DATE(NVL('2025-09-01', '2025-09-01'), 'YYYY-MM-DD') d_start,
         TO_DATE(NVL('2026-08-31',   '2026-08-31'), 'YYYY-MM-DD') + 1 d_end
  FROM dual
),
org AS (                 -- ангилал HR_ORGANIZATIONS-оос (сүүлийн хувилбар)
  SELECT organization_id, legal_name,
    CASE WHEN organization_id IN (9129073, 9039244) THEN NULL                     -- Excel дээр «бусад» бүлэгт (DB-д VOCATIONAL). ТААМАГЛАЛ: гараар оноосон
         WHEN mode_id = 'VOCATIONAL' THEN 1
         WHEN mode_id = 'PROFESSIONAL' AND organization_property_id IN ('501','1004','502','503') THEN 1  -- Excel: хувийн МСҮТ «Хувийн МБС»-д
    END is_vocational,
    CASE WHEN mode_id = 'POLYTECHNIC' THEN 1 END is_pk,
    CASE WHEN mode_id = 'PROFESSIONAL' AND organization_property_id NOT IN ('501','1004','502','503') THEN 1 END is_profesional_org,
    CASE WHEN mode_id = 'OTHERS' OR organization_id IN (9129073, 9039244) THEN 1 END is_other_org,
    CASE WHEN organization_property_id IN ('102','1005','103') THEN 1 END government_property_full,   -- 103: Excel дээр Төмөр замын ПК төрийн
    CASE WHEN organization_property_id = '1006'                THEN 1 END government_included,
    CASE WHEN organization_property_id = '104'                 THEN 1 END government_property_cooperated, -- 502-ыг хассан: Excel дээр хувийн
    CASE WHEN organization_property_id IN ('204','202')        THEN 1 END province_property_full,
    CASE WHEN organization_property_id IN ('203','1015')       THEN 1 END province_included,
    CASE WHEN organization_property_id = '1016'                THEN 1 END province_property_cooperated,
    CASE WHEN organization_property_id IN ('501','1004')       THEN 1 END mn_personal_prorperty,
    CASE WHEN organization_property_id = '502'                 THEN 1 END foreign_cooperated_personal,
    CASE WHEN organization_property_id = '503'                 THEN 1 END foreign_personal_property
  FROM (
    SELECT h.*, ROW_NUMBER() OVER (PARTITION BY h.organization_id
                                   ORDER BY h.effective_end_date DESC, h.effective_start_date DESC) rn
    FROM tvets_data.hr_organizations h
  ) WHERE rn = 1
),
cond AS (                -- идэвхтэй тусгай зөвшөөрлийн нөхцөл (байгууллага × индекс × түвшин)
  SELECT l.institution_id, lc.education_field_id, lc.education_level, lc.status, lc.is_accreditation, lc.expired_date,
    CASE WHEN lc.effective_start_date < p.d_start
          AND (lc.status = 'A' OR lc.last_updated_date >= p.d_start) THEN 1 ELSE 0 END is_prev,
    CASE WHEN lc.effective_start_date >= p.d_start AND lc.effective_start_date < p.d_end THEN 1 ELSE 0 END is_new,
    CASE WHEN lc.status = 'I' AND lc.last_updated_date >= p.d_start AND lc.last_updated_date < p.d_end THEN 1 ELSE 0 END is_rem
  FROM tvets_data.lc_license_conditions lc
  JOIN tvets_data.lc_licenses l
    ON l.license_id = lc.license_id AND SYSDATE BETWEEN l.effective_start_date AND l.effective_end_date
  CROSS JOIN prm p
),
dur AS (                 -- хугацаа: батлагдсан квотоос (бүх элсэлтийн жил нийлсэн). ТААМАГЛАЛ: Баян-Өлгий дээр 29-өөс 27 таарсан
  SELECT institution_id, education_field_id, education_level,
    MAX(CASE WHEN program_duration = 1   THEN 1 END) d1,
    MAX(CASE WHEN program_duration = 1.5 THEN 1 END) d15,
    MAX(CASE WHEN program_duration = 3   THEN 1 END) d3
  FROM tvets_data.lc_enrollment_kvots
  WHERE kvot_status = 'APPROVED' AND i_status = 'A'
  GROUP BY institution_id, education_field_id, education_level
),
shf AS (                 -- сургалтын хэлбэр: сургалтын хөтөлбөрөөс (байгаа эсэх)
  SELECT institution_id, education_field_id,
    MAX(CASE WHEN academic_shift = 'DAY'    THEN 1 END) s_day,
    MAX(CASE WHEN academic_shift = 'NIGHT'  THEN 1 END) s_night,
    MAX(CASE WHEN academic_shift = 'HOSMOG' THEN 1 END) s_hosmog
  FROM tvets_data.tvets_programs
  WHERE status = 'A'
  GROUP BY institution_id, education_field_id
),
cd AS (                  -- нөхцөл бүрийг хугацаагаар задлах. Хугацаа олдохгүй бол «Бүгд»-д 1 гэж тоолно
  SELECT c.*,
    CASE WHEN c.education_level = 'TECHNICAL'    THEN NVL(d.d15,0) END t15,
    CASE WHEN c.education_level = 'TECHNICAL'    THEN NVL(d.d3,0)  END t3,
    CASE WHEN c.education_level = 'PROFESSIONAL' THEN NVL(d.d1,0)  END p1,
    CASE WHEN c.education_level = 'PROFESSIONAL' THEN NVL(d.d3,0)  END p3,
    CASE WHEN c.education_level = 'TECHNICAL'    THEN GREATEST(NVL(d.d15,0) + NVL(d.d3,0), 1) END tn,
    CASE WHEN c.education_level = 'PROFESSIONAL' THEN GREATEST(NVL(d.d1,0)  + NVL(d.d3,0), 1) END pn
  FROM cond c
  LEFT JOIN dur d ON d.institution_id = c.institution_id AND d.education_field_id = c.education_field_id
                 AND d.education_level = c.education_level
),
agg AS (
  SELECT institution_id, education_field_id,
    SUM(is_prev*tn) prev_tech, SUM(is_prev*t15) prev_tech_15, SUM(is_prev*t3) prev_tech_3,
    SUM(is_prev*pn) prev_prof, SUM(is_prev*p1)  prev_prof_1,  SUM(is_prev*p3) prev_prof_3,
    SUM(is_new*tn)  new_tech,  SUM(is_new*t15)  new_tech_15,  SUM(is_new*t3)  new_tech_3,
    SUM(is_new*pn)  new_prof,  SUM(is_new*p1)   new_prof_1,   SUM(is_new*p3)  new_prof_3,
    SUM(is_rem*tn)  rem_tech,  SUM(is_rem*t15)  rem_tech_15,  SUM(is_rem*t3)  rem_tech_3,
    SUM(is_rem*pn)  rem_prof,  SUM(is_rem*p1)   rem_prof_1,   SUM(is_rem*p3)  rem_prof_3,
    MAX(CASE WHEN education_level = 'PROFESSIONAL' THEN 'III-IV' END) q_prof,
    MAX(CASE WHEN education_level = 'TECHNICAL'    THEN 'V-VI'   END) q_tech,
    SUM(CASE WHEN is_accreditation = 'Y' AND status = 'A' THEN 1 END) accr_all,
    MAX(expired_date) expired_date
  FROM cd
  GROUP BY institution_id, education_field_id
)
SELECT o.*,
  bi.index_name_general broad_field_name, LTRIM(bi.index_code, '0') index_code, bi.index_name,
  CASE WHEN a.q_prof IS NOT NULL AND a.q_tech IS NOT NULL THEN a.q_prof || ', ' || a.q_tech ELSE NVL(a.q_prof, a.q_tech) END qual_level,
  NVL(a.prev_tech,0) + NVL(a.prev_prof,0) prev_all, a.prev_tech, a.prev_tech_15, a.prev_tech_3, a.prev_prof, a.prev_prof_1, a.prev_prof_3,
  NVL(a.new_tech,0)  + NVL(a.new_prof,0)  new_all,  a.new_tech,  a.new_tech_15,  a.new_tech_3,  a.new_prof,  a.new_prof_1,  a.new_prof_3,
  NVL(a.rem_tech,0)  + NVL(a.rem_prof,0)  rem_all,  a.rem_tech,  a.rem_tech_15,  a.rem_tech_3,  a.rem_prof,  a.rem_prof_1,  a.rem_prof_3,
  NVL(a.prev_tech,0) + NVL(a.prev_prof,0) + NVL(a.new_tech,0) + NVL(a.new_prof,0) - NVL(a.rem_tech,0) - NVL(a.rem_prof,0) tot_all,
  NVL(a.prev_tech,0) + NVL(a.new_tech,0) - NVL(a.rem_tech,0) tot_tech,
  NVL(a.prev_tech_15,0) + NVL(a.new_tech_15,0) - NVL(a.rem_tech_15,0) tot_tech_15,
  NVL(a.prev_tech_3,0)  + NVL(a.new_tech_3,0)  - NVL(a.rem_tech_3,0)  tot_tech_3,
  NVL(a.prev_prof,0) + NVL(a.new_prof,0) - NVL(a.rem_prof,0) tot_prof,
  NVL(a.prev_prof_1,0)  + NVL(a.new_prof_1,0)  - NVL(a.rem_prof_1,0)  tot_prof_1,
  NVL(a.prev_prof_3,0)  + NVL(a.new_prof_3,0)  - NVL(a.rem_prof_3,0)  tot_prof_3,
  s.s_day shift_day, s.s_night shift_night, s.s_hosmog shift_hosmog, CAST(NULL AS NUMBER) shift_employment,   -- ❓ хөдөлмөр эрхлэлтийн хэлбэр олдоогүй
  a.expired_date,
  a.accr_all, CAST(NULL AS NUMBER) accr_intl, CAST(NULL AS NUMBER) accr_dom                                    -- ❓ олон улсын/дотоодын ялгах талбар олдоогүй
FROM agg a
JOIN org o ON o.organization_id = a.institution_id
JOIN tvets_data.bs_index bi ON bi.id = a.education_field_id
LEFT JOIN shf s ON s.institution_id = a.institution_id AND s.education_field_id = a.education_field_id
);
prompt ### T2 Bayan-Ulgii
SELECT index_code, qual_level, prev_all, prev_prof_1, prev_prof_3, new_all, rem_all, shift_day FROM (
WITH prm AS (
  SELECT TO_DATE(NVL('2025-09-01', '2025-09-01'), 'YYYY-MM-DD') d_start,
         TO_DATE(NVL('2026-08-31',   '2026-08-31'), 'YYYY-MM-DD') + 1 d_end
  FROM dual
),
org AS (                 -- ангилал HR_ORGANIZATIONS-оос (сүүлийн хувилбар)
  SELECT organization_id, legal_name,
    CASE WHEN organization_id IN (9129073, 9039244) THEN NULL                     -- Excel дээр «бусад» бүлэгт (DB-д VOCATIONAL). ТААМАГЛАЛ: гараар оноосон
         WHEN mode_id = 'VOCATIONAL' THEN 1
         WHEN mode_id = 'PROFESSIONAL' AND organization_property_id IN ('501','1004','502','503') THEN 1  -- Excel: хувийн МСҮТ «Хувийн МБС»-д
    END is_vocational,
    CASE WHEN mode_id = 'POLYTECHNIC' THEN 1 END is_pk,
    CASE WHEN mode_id = 'PROFESSIONAL' AND organization_property_id NOT IN ('501','1004','502','503') THEN 1 END is_profesional_org,
    CASE WHEN mode_id = 'OTHERS' OR organization_id IN (9129073, 9039244) THEN 1 END is_other_org,
    CASE WHEN organization_property_id IN ('102','1005','103') THEN 1 END government_property_full,   -- 103: Excel дээр Төмөр замын ПК төрийн
    CASE WHEN organization_property_id = '1006'                THEN 1 END government_included,
    CASE WHEN organization_property_id = '104'                 THEN 1 END government_property_cooperated, -- 502-ыг хассан: Excel дээр хувийн
    CASE WHEN organization_property_id IN ('204','202')        THEN 1 END province_property_full,
    CASE WHEN organization_property_id IN ('203','1015')       THEN 1 END province_included,
    CASE WHEN organization_property_id = '1016'                THEN 1 END province_property_cooperated,
    CASE WHEN organization_property_id IN ('501','1004')       THEN 1 END mn_personal_prorperty,
    CASE WHEN organization_property_id = '502'                 THEN 1 END foreign_cooperated_personal,
    CASE WHEN organization_property_id = '503'                 THEN 1 END foreign_personal_property
  FROM (
    SELECT h.*, ROW_NUMBER() OVER (PARTITION BY h.organization_id
                                   ORDER BY h.effective_end_date DESC, h.effective_start_date DESC) rn
    FROM tvets_data.hr_organizations h
  ) WHERE rn = 1
),
cond AS (                -- идэвхтэй тусгай зөвшөөрлийн нөхцөл (байгууллага × индекс × түвшин)
  SELECT l.institution_id, lc.education_field_id, lc.education_level, lc.status, lc.is_accreditation, lc.expired_date,
    CASE WHEN lc.effective_start_date < p.d_start
          AND (lc.status = 'A' OR lc.last_updated_date >= p.d_start) THEN 1 ELSE 0 END is_prev,
    CASE WHEN lc.effective_start_date >= p.d_start AND lc.effective_start_date < p.d_end THEN 1 ELSE 0 END is_new,
    CASE WHEN lc.status = 'I' AND lc.last_updated_date >= p.d_start AND lc.last_updated_date < p.d_end THEN 1 ELSE 0 END is_rem
  FROM tvets_data.lc_license_conditions lc
  JOIN tvets_data.lc_licenses l
    ON l.license_id = lc.license_id AND SYSDATE BETWEEN l.effective_start_date AND l.effective_end_date
  CROSS JOIN prm p
),
dur AS (                 -- хугацаа: батлагдсан квотоос (бүх элсэлтийн жил нийлсэн). ТААМАГЛАЛ: Баян-Өлгий дээр 29-өөс 27 таарсан
  SELECT institution_id, education_field_id, education_level,
    MAX(CASE WHEN program_duration = 1   THEN 1 END) d1,
    MAX(CASE WHEN program_duration = 1.5 THEN 1 END) d15,
    MAX(CASE WHEN program_duration = 3   THEN 1 END) d3
  FROM tvets_data.lc_enrollment_kvots
  WHERE kvot_status = 'APPROVED' AND i_status = 'A'
  GROUP BY institution_id, education_field_id, education_level
),
shf AS (                 -- сургалтын хэлбэр: сургалтын хөтөлбөрөөс (байгаа эсэх)
  SELECT institution_id, education_field_id,
    MAX(CASE WHEN academic_shift = 'DAY'    THEN 1 END) s_day,
    MAX(CASE WHEN academic_shift = 'NIGHT'  THEN 1 END) s_night,
    MAX(CASE WHEN academic_shift = 'HOSMOG' THEN 1 END) s_hosmog
  FROM tvets_data.tvets_programs
  WHERE status = 'A'
  GROUP BY institution_id, education_field_id
),
cd AS (                  -- нөхцөл бүрийг хугацаагаар задлах. Хугацаа олдохгүй бол «Бүгд»-д 1 гэж тоолно
  SELECT c.*,
    CASE WHEN c.education_level = 'TECHNICAL'    THEN NVL(d.d15,0) END t15,
    CASE WHEN c.education_level = 'TECHNICAL'    THEN NVL(d.d3,0)  END t3,
    CASE WHEN c.education_level = 'PROFESSIONAL' THEN NVL(d.d1,0)  END p1,
    CASE WHEN c.education_level = 'PROFESSIONAL' THEN NVL(d.d3,0)  END p3,
    CASE WHEN c.education_level = 'TECHNICAL'    THEN GREATEST(NVL(d.d15,0) + NVL(d.d3,0), 1) END tn,
    CASE WHEN c.education_level = 'PROFESSIONAL' THEN GREATEST(NVL(d.d1,0)  + NVL(d.d3,0), 1) END pn
  FROM cond c
  LEFT JOIN dur d ON d.institution_id = c.institution_id AND d.education_field_id = c.education_field_id
                 AND d.education_level = c.education_level
),
agg AS (
  SELECT institution_id, education_field_id,
    SUM(is_prev*tn) prev_tech, SUM(is_prev*t15) prev_tech_15, SUM(is_prev*t3) prev_tech_3,
    SUM(is_prev*pn) prev_prof, SUM(is_prev*p1)  prev_prof_1,  SUM(is_prev*p3) prev_prof_3,
    SUM(is_new*tn)  new_tech,  SUM(is_new*t15)  new_tech_15,  SUM(is_new*t3)  new_tech_3,
    SUM(is_new*pn)  new_prof,  SUM(is_new*p1)   new_prof_1,   SUM(is_new*p3)  new_prof_3,
    SUM(is_rem*tn)  rem_tech,  SUM(is_rem*t15)  rem_tech_15,  SUM(is_rem*t3)  rem_tech_3,
    SUM(is_rem*pn)  rem_prof,  SUM(is_rem*p1)   rem_prof_1,   SUM(is_rem*p3)  rem_prof_3,
    MAX(CASE WHEN education_level = 'PROFESSIONAL' THEN 'III-IV' END) q_prof,
    MAX(CASE WHEN education_level = 'TECHNICAL'    THEN 'V-VI'   END) q_tech,
    SUM(CASE WHEN is_accreditation = 'Y' AND status = 'A' THEN 1 END) accr_all,
    MAX(expired_date) expired_date
  FROM cd
  GROUP BY institution_id, education_field_id
)
SELECT o.*,
  bi.index_name_general broad_field_name, LTRIM(bi.index_code, '0') index_code, bi.index_name,
  CASE WHEN a.q_prof IS NOT NULL AND a.q_tech IS NOT NULL THEN a.q_prof || ', ' || a.q_tech ELSE NVL(a.q_prof, a.q_tech) END qual_level,
  NVL(a.prev_tech,0) + NVL(a.prev_prof,0) prev_all, a.prev_tech, a.prev_tech_15, a.prev_tech_3, a.prev_prof, a.prev_prof_1, a.prev_prof_3,
  NVL(a.new_tech,0)  + NVL(a.new_prof,0)  new_all,  a.new_tech,  a.new_tech_15,  a.new_tech_3,  a.new_prof,  a.new_prof_1,  a.new_prof_3,
  NVL(a.rem_tech,0)  + NVL(a.rem_prof,0)  rem_all,  a.rem_tech,  a.rem_tech_15,  a.rem_tech_3,  a.rem_prof,  a.rem_prof_1,  a.rem_prof_3,
  NVL(a.prev_tech,0) + NVL(a.prev_prof,0) + NVL(a.new_tech,0) + NVL(a.new_prof,0) - NVL(a.rem_tech,0) - NVL(a.rem_prof,0) tot_all,
  NVL(a.prev_tech,0) + NVL(a.new_tech,0) - NVL(a.rem_tech,0) tot_tech,
  NVL(a.prev_tech_15,0) + NVL(a.new_tech_15,0) - NVL(a.rem_tech_15,0) tot_tech_15,
  NVL(a.prev_tech_3,0)  + NVL(a.new_tech_3,0)  - NVL(a.rem_tech_3,0)  tot_tech_3,
  NVL(a.prev_prof,0) + NVL(a.new_prof,0) - NVL(a.rem_prof,0) tot_prof,
  NVL(a.prev_prof_1,0)  + NVL(a.new_prof_1,0)  - NVL(a.rem_prof_1,0)  tot_prof_1,
  NVL(a.prev_prof_3,0)  + NVL(a.new_prof_3,0)  - NVL(a.rem_prof_3,0)  tot_prof_3,
  s.s_day shift_day, s.s_night shift_night, s.s_hosmog shift_hosmog, CAST(NULL AS NUMBER) shift_employment,   -- ❓ хөдөлмөр эрхлэлтийн хэлбэр олдоогүй
  a.expired_date,
  a.accr_all, CAST(NULL AS NUMBER) accr_intl, CAST(NULL AS NUMBER) accr_dom                                    -- ❓ олон улсын/дотоодын ялгах талбар олдоогүй
FROM agg a
JOIN org o ON o.organization_id = a.institution_id
JOIN tvets_data.bs_index bi ON bi.id = a.education_field_id
LEFT JOIN shf s ON s.institution_id = a.institution_id AND s.education_field_id = a.education_field_id
) WHERE organization_id = 9003738 ORDER BY 1;
prompt ### T3 groups
SELECT is_pk, is_vocational, is_profesional_org, is_other_org, government_property_full, government_property_cooperated, mn_personal_prorperty, foreign_cooperated_personal, COUNT(DISTINCT organization_id) orgs FROM (
WITH prm AS (
  SELECT TO_DATE(NVL('2025-09-01', '2025-09-01'), 'YYYY-MM-DD') d_start,
         TO_DATE(NVL('2026-08-31',   '2026-08-31'), 'YYYY-MM-DD') + 1 d_end
  FROM dual
),
org AS (                 -- ангилал HR_ORGANIZATIONS-оос (сүүлийн хувилбар)
  SELECT organization_id, legal_name,
    CASE WHEN organization_id IN (9129073, 9039244) THEN NULL                     -- Excel дээр «бусад» бүлэгт (DB-д VOCATIONAL). ТААМАГЛАЛ: гараар оноосон
         WHEN mode_id = 'VOCATIONAL' THEN 1
         WHEN mode_id = 'PROFESSIONAL' AND organization_property_id IN ('501','1004','502','503') THEN 1  -- Excel: хувийн МСҮТ «Хувийн МБС»-д
    END is_vocational,
    CASE WHEN mode_id = 'POLYTECHNIC' THEN 1 END is_pk,
    CASE WHEN mode_id = 'PROFESSIONAL' AND organization_property_id NOT IN ('501','1004','502','503') THEN 1 END is_profesional_org,
    CASE WHEN mode_id = 'OTHERS' OR organization_id IN (9129073, 9039244) THEN 1 END is_other_org,
    CASE WHEN organization_property_id IN ('102','1005','103') THEN 1 END government_property_full,   -- 103: Excel дээр Төмөр замын ПК төрийн
    CASE WHEN organization_property_id = '1006'                THEN 1 END government_included,
    CASE WHEN organization_property_id = '104'                 THEN 1 END government_property_cooperated, -- 502-ыг хассан: Excel дээр хувийн
    CASE WHEN organization_property_id IN ('204','202')        THEN 1 END province_property_full,
    CASE WHEN organization_property_id IN ('203','1015')       THEN 1 END province_included,
    CASE WHEN organization_property_id = '1016'                THEN 1 END province_property_cooperated,
    CASE WHEN organization_property_id IN ('501','1004')       THEN 1 END mn_personal_prorperty,
    CASE WHEN organization_property_id = '502'                 THEN 1 END foreign_cooperated_personal,
    CASE WHEN organization_property_id = '503'                 THEN 1 END foreign_personal_property
  FROM (
    SELECT h.*, ROW_NUMBER() OVER (PARTITION BY h.organization_id
                                   ORDER BY h.effective_end_date DESC, h.effective_start_date DESC) rn
    FROM tvets_data.hr_organizations h
  ) WHERE rn = 1
),
cond AS (                -- идэвхтэй тусгай зөвшөөрлийн нөхцөл (байгууллага × индекс × түвшин)
  SELECT l.institution_id, lc.education_field_id, lc.education_level, lc.status, lc.is_accreditation, lc.expired_date,
    CASE WHEN lc.effective_start_date < p.d_start
          AND (lc.status = 'A' OR lc.last_updated_date >= p.d_start) THEN 1 ELSE 0 END is_prev,
    CASE WHEN lc.effective_start_date >= p.d_start AND lc.effective_start_date < p.d_end THEN 1 ELSE 0 END is_new,
    CASE WHEN lc.status = 'I' AND lc.last_updated_date >= p.d_start AND lc.last_updated_date < p.d_end THEN 1 ELSE 0 END is_rem
  FROM tvets_data.lc_license_conditions lc
  JOIN tvets_data.lc_licenses l
    ON l.license_id = lc.license_id AND SYSDATE BETWEEN l.effective_start_date AND l.effective_end_date
  CROSS JOIN prm p
),
dur AS (                 -- хугацаа: батлагдсан квотоос (бүх элсэлтийн жил нийлсэн). ТААМАГЛАЛ: Баян-Өлгий дээр 29-өөс 27 таарсан
  SELECT institution_id, education_field_id, education_level,
    MAX(CASE WHEN program_duration = 1   THEN 1 END) d1,
    MAX(CASE WHEN program_duration = 1.5 THEN 1 END) d15,
    MAX(CASE WHEN program_duration = 3   THEN 1 END) d3
  FROM tvets_data.lc_enrollment_kvots
  WHERE kvot_status = 'APPROVED' AND i_status = 'A'
  GROUP BY institution_id, education_field_id, education_level
),
shf AS (                 -- сургалтын хэлбэр: сургалтын хөтөлбөрөөс (байгаа эсэх)
  SELECT institution_id, education_field_id,
    MAX(CASE WHEN academic_shift = 'DAY'    THEN 1 END) s_day,
    MAX(CASE WHEN academic_shift = 'NIGHT'  THEN 1 END) s_night,
    MAX(CASE WHEN academic_shift = 'HOSMOG' THEN 1 END) s_hosmog
  FROM tvets_data.tvets_programs
  WHERE status = 'A'
  GROUP BY institution_id, education_field_id
),
cd AS (                  -- нөхцөл бүрийг хугацаагаар задлах. Хугацаа олдохгүй бол «Бүгд»-д 1 гэж тоолно
  SELECT c.*,
    CASE WHEN c.education_level = 'TECHNICAL'    THEN NVL(d.d15,0) END t15,
    CASE WHEN c.education_level = 'TECHNICAL'    THEN NVL(d.d3,0)  END t3,
    CASE WHEN c.education_level = 'PROFESSIONAL' THEN NVL(d.d1,0)  END p1,
    CASE WHEN c.education_level = 'PROFESSIONAL' THEN NVL(d.d3,0)  END p3,
    CASE WHEN c.education_level = 'TECHNICAL'    THEN GREATEST(NVL(d.d15,0) + NVL(d.d3,0), 1) END tn,
    CASE WHEN c.education_level = 'PROFESSIONAL' THEN GREATEST(NVL(d.d1,0)  + NVL(d.d3,0), 1) END pn
  FROM cond c
  LEFT JOIN dur d ON d.institution_id = c.institution_id AND d.education_field_id = c.education_field_id
                 AND d.education_level = c.education_level
),
agg AS (
  SELECT institution_id, education_field_id,
    SUM(is_prev*tn) prev_tech, SUM(is_prev*t15) prev_tech_15, SUM(is_prev*t3) prev_tech_3,
    SUM(is_prev*pn) prev_prof, SUM(is_prev*p1)  prev_prof_1,  SUM(is_prev*p3) prev_prof_3,
    SUM(is_new*tn)  new_tech,  SUM(is_new*t15)  new_tech_15,  SUM(is_new*t3)  new_tech_3,
    SUM(is_new*pn)  new_prof,  SUM(is_new*p1)   new_prof_1,   SUM(is_new*p3)  new_prof_3,
    SUM(is_rem*tn)  rem_tech,  SUM(is_rem*t15)  rem_tech_15,  SUM(is_rem*t3)  rem_tech_3,
    SUM(is_rem*pn)  rem_prof,  SUM(is_rem*p1)   rem_prof_1,   SUM(is_rem*p3)  rem_prof_3,
    MAX(CASE WHEN education_level = 'PROFESSIONAL' THEN 'III-IV' END) q_prof,
    MAX(CASE WHEN education_level = 'TECHNICAL'    THEN 'V-VI'   END) q_tech,
    SUM(CASE WHEN is_accreditation = 'Y' AND status = 'A' THEN 1 END) accr_all,
    MAX(expired_date) expired_date
  FROM cd
  GROUP BY institution_id, education_field_id
)
SELECT o.*,
  bi.index_name_general broad_field_name, LTRIM(bi.index_code, '0') index_code, bi.index_name,
  CASE WHEN a.q_prof IS NOT NULL AND a.q_tech IS NOT NULL THEN a.q_prof || ', ' || a.q_tech ELSE NVL(a.q_prof, a.q_tech) END qual_level,
  NVL(a.prev_tech,0) + NVL(a.prev_prof,0) prev_all, a.prev_tech, a.prev_tech_15, a.prev_tech_3, a.prev_prof, a.prev_prof_1, a.prev_prof_3,
  NVL(a.new_tech,0)  + NVL(a.new_prof,0)  new_all,  a.new_tech,  a.new_tech_15,  a.new_tech_3,  a.new_prof,  a.new_prof_1,  a.new_prof_3,
  NVL(a.rem_tech,0)  + NVL(a.rem_prof,0)  rem_all,  a.rem_tech,  a.rem_tech_15,  a.rem_tech_3,  a.rem_prof,  a.rem_prof_1,  a.rem_prof_3,
  NVL(a.prev_tech,0) + NVL(a.prev_prof,0) + NVL(a.new_tech,0) + NVL(a.new_prof,0) - NVL(a.rem_tech,0) - NVL(a.rem_prof,0) tot_all,
  NVL(a.prev_tech,0) + NVL(a.new_tech,0) - NVL(a.rem_tech,0) tot_tech,
  NVL(a.prev_tech_15,0) + NVL(a.new_tech_15,0) - NVL(a.rem_tech_15,0) tot_tech_15,
  NVL(a.prev_tech_3,0)  + NVL(a.new_tech_3,0)  - NVL(a.rem_tech_3,0)  tot_tech_3,
  NVL(a.prev_prof,0) + NVL(a.new_prof,0) - NVL(a.rem_prof,0) tot_prof,
  NVL(a.prev_prof_1,0)  + NVL(a.new_prof_1,0)  - NVL(a.rem_prof_1,0)  tot_prof_1,
  NVL(a.prev_prof_3,0)  + NVL(a.new_prof_3,0)  - NVL(a.rem_prof_3,0)  tot_prof_3,
  s.s_day shift_day, s.s_night shift_night, s.s_hosmog shift_hosmog, CAST(NULL AS NUMBER) shift_employment,   -- ❓ хөдөлмөр эрхлэлтийн хэлбэр олдоогүй
  a.expired_date,
  a.accr_all, CAST(NULL AS NUMBER) accr_intl, CAST(NULL AS NUMBER) accr_dom                                    -- ❓ олон улсын/дотоодын ялгах талбар олдоогүй
FROM agg a
JOIN org o ON o.organization_id = a.institution_id
JOIN tvets_data.bs_index bi ON bi.id = a.education_field_id
LEFT JOIN shf s ON s.institution_id = a.institution_id AND s.education_field_id = a.education_field_id
) GROUP BY is_pk, is_vocational, is_profesional_org, is_other_org, government_property_full, government_property_cooperated, mn_personal_prorperty, foreign_cooperated_personal;
spool off
exit
