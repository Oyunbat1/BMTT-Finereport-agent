-- ТМБ-5 тусгай зөвшөөрөл — FineReport dataset `ds1` (холболт TVET_REAL), v4
-- v4: хүснэгт бүрт идэвхтэй мөрийн нөхцөл нэмсэн: STATUS = 'A' AND SYSDATE BETWEEN EFFECTIVE_START_DATE AND EFFECTIVE_END_DATE
--     (BS_INDEX: START_DATE/END_DATE). NVL(end, SYSDATE) — дуусах огноо хоосон мөрийг хасахгүйн тулд.
--     Тест (2026-10-19, output/tmb5/test_v4b.csv): v3-тай бүх тоо таарсан, зөвхөн хосмог 74→75 (доор checklist).
-- Параметр: p_start, p_end ('YYYY-MM-DD'). Хоосон бол 2025-09-01 / 2026-08-31 (ТААМАГЛАЛ: тайлант хугацаа)
-- Мөр = байгууллага × мэргэжлийн индекс.
WITH prm AS (
  SELECT TO_DATE(NVL('${p_start}', '2025-09-01'), 'YYYY-MM-DD') d_start,
         TO_DATE(NVL('${p_end}',   '2026-08-31'), 'YYYY-MM-DD') + 1 d_end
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
    WHERE h.status = 'A'                                                               -- ТААМАГЛАЛ: HR_ORGANIZATIONS.STATUS нь A/I (тайлбар зөвхөн «Статус»)
      AND SYSDATE BETWEEN h.effective_start_date AND NVL(h.effective_end_date, SYSDATE) -- одоогийн хувилбар; ROW_NUMBER нь давхцал гарвал 1-ийг үлдээнэ
  ) WHERE rn = 1
),
cond AS (                -- идэвхтэй тусгай зөвшөөрлийн нөхцөл (байгууллага × индекс × түвшин)
  SELECT l.institution_id, lc.education_field_id, lc.education_level, lc.status, lc.is_accreditation, lc.expired_date,
    CASE WHEN lc.effective_start_date < p.d_start
          AND (lc.status = 'A' OR lc.last_updated_date >= p.d_start) THEN 1 ELSE 0 END is_prev,
    CASE WHEN lc.effective_start_date >= p.d_start AND lc.effective_start_date < p.d_end THEN 1 ELSE 0 END is_new,  -- STATUS шалгахгүй: хугацаанд нэмэгдээд хасагдсан нь is_rem-ээр цэвэрлэгдэнэ
    CASE WHEN lc.status = 'I' AND lc.last_updated_date >= p.d_start AND lc.last_updated_date < p.d_end THEN 1 ELSE 0 END is_rem
  FROM tvets_data.lc_license_conditions lc
  JOIN tvets_data.lc_licenses l
    ON l.license_id = lc.license_id
   AND l.status = 'A'                                                                   -- идэвхтэй бичлэг [A/I]
   AND SYSDATE BETWEEN l.effective_start_date AND NVL(l.effective_end_date, SYSDATE)
  CROSS JOIN prm p
  WHERE SYSDATE BETWEEN lc.effective_start_date AND NVL(lc.effective_end_date, SYSDATE)   -- нөхцөлийн одоогийн хувилбар (түүхийн хувилбар давхар тоолохгүй)
  -- STATUS-ыг энд шүүхгүй: 'I' мөр «Хасагдсан» (is_rem)-д хэрэгтэй. is_prev нь 'A'-г CASE дотор шалгана.
  -- ТААМАГЛАЛ: хасагдсан нөхцөл одоогийн хувилбартаа STATUS='I' болж үлддэг (end_date хаагддаггүй). Тест: rem_all v3=6 хэвээр байх ёстой
),
dur AS (                 -- хугацаа: батлагдсан квотоос (бүх элсэлтийн жил нийлсэн). ТААМАГЛАЛ: Баян-Өлгий дээр 29-өөс 27 таарсан
  SELECT institution_id, education_field_id, education_level,
    MAX(CASE WHEN program_duration = 1   THEN 1 END) d1,
    MAX(CASE WHEN program_duration = 1.5 THEN 1 END) d15,
    MAX(CASE WHEN program_duration = 3   THEN 1 END) d3
  FROM tvets_data.lc_enrollment_kvots
  WHERE kvot_status = 'APPROVED' AND i_status = 'A'
  -- SYSDATE effective нөхцөл ТАВИХГҮЙ: EFFECTIVE_START/END_DATE 2795 мөр бүгдэд NULL (тест 2026-10-19, T4).
  -- SYSDATE BETWEEN NULL ... нь бүх мөрийг хасаж, 1/1.5/3 жилийн задаргааг 0 болгосон. I_STATUS='A' хангалттай.
  GROUP BY institution_id, education_field_id, education_level
),
shf AS (                 -- сургалтын хэлбэр: сургалтын хөтөлбөрөөс (байгаа эсэх)
  SELECT institution_id, education_field_id,
    MAX(CASE WHEN academic_shift = 'DAY'    THEN 1 END) s_day,
    MAX(CASE WHEN academic_shift = 'NIGHT'  THEN 1 END) s_night,
    MAX(CASE WHEN academic_shift = 'HOSMOG' THEN 1 END) s_hosmog
  FROM tvets_data.tvets_programs
  WHERE status = 'A'
    AND SYSDATE BETWEEN effective_start_date AND NVL(effective_end_date, SYSDATE)        -- хөтөлбөрийн одоогийн хувилбар
  -- ТААМАГЛАЛ: PROGRAM_STATUS (DRAFT/ACTIVE/PENDING/REJECTED)-ыг шүүгээгүй. 'ACTIVE' болговол DRAFT хөтөлбөрийн ээлж тоологдохгүй — шийдвэр хэрэгтэй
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
 AND bi.status = 'A'                                                                    -- ТААМАГЛАЛ: BS_INDEX.STATUS нь A/I
 AND SYSDATE BETWEEN bi.start_date AND NVL(bi.end_date, SYSDATE)                        -- хүчинтэй индекс (хаагдсан индексийн мөр гарахгүй)
LEFT JOIN shf s ON s.institution_id = a.institution_id AND s.education_field_id = a.education_field_id
ORDER BY o.legal_name, bi.index_code
