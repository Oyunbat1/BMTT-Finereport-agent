set sqlformat csv
set feedback off
spool output/tmb5/test_result.csv
prompt ### T1 totals
SELECT COUNT(*) rows_, COUNT(DISTINCT organization_id) orgs, SUM(prev_all) prev_, SUM(new_all) new_, SUM(rem_all) rem_, SUM(tot_all) tot_, SUM(accr_all) accr_, COUNT(expired_date) has_expiry FROM (
WITH org AS (            -- V_REPORT_..._2026 нэг байгууллагад 2 мөр өгөх тохиолдол бий (Багануур) -> GROUP BY-аар нэг мөр болгоно
  SELECT organization_id, MAX(legal_name) legal_name,
         MAX(is_pk) is_pk, MAX(is_vocational) is_vocational, MAX(is_profesional_org) is_profesional_org, MAX(is_other_org) is_other_org,
         MAX(government_property_full) government_property_full, MAX(government_included) government_included,
         MAX(government_property_cooperated) government_property_cooperated, MAX(province_property_full) province_property_full,
         MAX(province_included) province_included, MAX(province_property_cooperated) province_property_cooperated,
         MAX(mn_personal_prorperty) mn_personal_prorperty, MAX(foreign_cooperated_personal) foreign_cooperated_personal,
         MAX(foreign_personal_property) foreign_personal_property
  FROM tvets_data.v_report_organization_summary_2026
  WHERE session_code = '2026020220260305' AND row_type = 'DETAIL'
  GROUP BY organization_id
),
cond AS (                -- идэвхтэй тусгай зөвшөөрлийн нөхцөл, шаардлага (LC_LICENSE_CONDITIONS_INDEX_LIST-ийн логик)
  SELECT l.institution_id, lc.education_field_id, lc.education_level, lc.status, lc.is_accreditation, lc.expired_date,
    -- ТААМАГЛАЛ: өмнөх = хугацаа эхлэхээс өмнө нэмэгдсэн, тэр үед идэвхтэй байсан
    CASE WHEN lc.effective_start_date < TO_DATE('2025-09-01','YYYY-MM-DD')
          AND (lc.status = 'A' OR lc.last_updated_date >= TO_DATE('2025-09-01','YYYY-MM-DD')) THEN 1 ELSE 0 END is_prev,
    -- ТААМАГЛАЛ: шинээр = хугацаан дотор effective_start_date-тэй
    CASE WHEN lc.effective_start_date >= TO_DATE('2025-09-01','YYYY-MM-DD')
          AND lc.effective_start_date <  TO_DATE('2026-08-31','YYYY-MM-DD') + 1 THEN 1 ELSE 0 END is_new,
    -- ТААМАГЛАЛ: хасагдсан = status 'I' болсон, сүүлд засагдсан огноо хугацаан дотор (effective_end_date бүгд 4712 тул ашиглах боломжгүй)
    CASE WHEN lc.status = 'I'
          AND lc.last_updated_date >= TO_DATE('2025-09-01','YYYY-MM-DD')
          AND lc.last_updated_date <  TO_DATE('2026-08-31','YYYY-MM-DD') + 1 THEN 1 ELSE 0 END is_rem
  FROM tvets_data.lc_license_conditions lc
  JOIN tvets_data.lc_licenses l
    ON l.license_id = lc.license_id AND SYSDATE BETWEEN l.effective_start_date AND l.effective_end_date
),
agg AS (
  SELECT c.institution_id, c.education_field_id,
    SUM(is_prev) prev_all, SUM(CASE WHEN education_level = 'TECHNICAL' THEN is_prev END) prev_tech, SUM(CASE WHEN education_level = 'PROFESSIONAL' THEN is_prev END) prev_prof,
    SUM(is_new)  new_all,  SUM(CASE WHEN education_level = 'TECHNICAL' THEN is_new  END) new_tech,  SUM(CASE WHEN education_level = 'PROFESSIONAL' THEN is_new  END) new_prof,
    SUM(is_rem)  rem_all,  SUM(CASE WHEN education_level = 'TECHNICAL' THEN is_rem  END) rem_tech,  SUM(CASE WHEN education_level = 'PROFESSIONAL' THEN is_rem  END) rem_prof,
    SUM(CASE WHEN is_accreditation = 'Y' AND status = 'A' THEN 1 END) accr_all,
    MAX(expired_date) expired_date
  FROM cond c
  GROUP BY c.institution_id, c.education_field_id
)
SELECT o.*,
  bi.index_name_general broad_field_name, bi.index_code, bi.index_name,
  CAST(NULL AS VARCHAR2(20)) qual_level,            -- ❓ Мэргэшлийн түвшин (III-IV): эх сурвалж олдоогүй
  a.prev_all, a.prev_tech, NULL prev_tech_15, NULL prev_tech_3, a.prev_prof, NULL prev_prof_1, NULL prev_prof_3,   -- ❓ хугацаа: PROGRAM_DURATION бүгд хоосон
  a.new_all,  a.new_tech,  NULL new_tech_15,  NULL new_tech_3,  a.new_prof,  NULL new_prof_1,  NULL new_prof_3,
  a.rem_all,  a.rem_tech,  NULL rem_tech_15,  NULL rem_tech_3,  a.rem_prof,  NULL rem_prof_1,  NULL rem_prof_3,
  a.prev_all + a.new_all - a.rem_all tot_all,
  NVL(a.prev_tech,0) + NVL(a.new_tech,0) - NVL(a.rem_tech,0) tot_tech, NULL tot_tech_15, NULL tot_tech_3,
  NVL(a.prev_prof,0) + NVL(a.new_prof,0) - NVL(a.rem_prof,0) tot_prof, NULL tot_prof_1, NULL tot_prof_3,
  NULL shift_day, NULL shift_night, NULL shift_hosmog, NULL shift_employment,   -- ❓ ACADEMIC_SHIFT бүгд хоосон
  a.expired_date,
  a.accr_all, NULL accr_intl, NULL accr_dom                                      -- ❓ олон улсын / дотоодын ялгах талбар олдоогүй
FROM agg a
JOIN org o ON o.organization_id = a.institution_id
JOIN tvets_data.bs_index bi ON bi.id = a.education_field_id
ORDER BY o.legal_name, bi.index_code
);
prompt ### T2 duplicate org x index
SELECT COUNT(*) dup FROM (SELECT organization_id, index_code FROM (
WITH org AS (            -- V_REPORT_..._2026 нэг байгууллагад 2 мөр өгөх тохиолдол бий (Багануур) -> GROUP BY-аар нэг мөр болгоно
  SELECT organization_id, MAX(legal_name) legal_name,
         MAX(is_pk) is_pk, MAX(is_vocational) is_vocational, MAX(is_profesional_org) is_profesional_org, MAX(is_other_org) is_other_org,
         MAX(government_property_full) government_property_full, MAX(government_included) government_included,
         MAX(government_property_cooperated) government_property_cooperated, MAX(province_property_full) province_property_full,
         MAX(province_included) province_included, MAX(province_property_cooperated) province_property_cooperated,
         MAX(mn_personal_prorperty) mn_personal_prorperty, MAX(foreign_cooperated_personal) foreign_cooperated_personal,
         MAX(foreign_personal_property) foreign_personal_property
  FROM tvets_data.v_report_organization_summary_2026
  WHERE session_code = '2026020220260305' AND row_type = 'DETAIL'
  GROUP BY organization_id
),
cond AS (                -- идэвхтэй тусгай зөвшөөрлийн нөхцөл, шаардлага (LC_LICENSE_CONDITIONS_INDEX_LIST-ийн логик)
  SELECT l.institution_id, lc.education_field_id, lc.education_level, lc.status, lc.is_accreditation, lc.expired_date,
    -- ТААМАГЛАЛ: өмнөх = хугацаа эхлэхээс өмнө нэмэгдсэн, тэр үед идэвхтэй байсан
    CASE WHEN lc.effective_start_date < TO_DATE('2025-09-01','YYYY-MM-DD')
          AND (lc.status = 'A' OR lc.last_updated_date >= TO_DATE('2025-09-01','YYYY-MM-DD')) THEN 1 ELSE 0 END is_prev,
    -- ТААМАГЛАЛ: шинээр = хугацаан дотор effective_start_date-тэй
    CASE WHEN lc.effective_start_date >= TO_DATE('2025-09-01','YYYY-MM-DD')
          AND lc.effective_start_date <  TO_DATE('2026-08-31','YYYY-MM-DD') + 1 THEN 1 ELSE 0 END is_new,
    -- ТААМАГЛАЛ: хасагдсан = status 'I' болсон, сүүлд засагдсан огноо хугацаан дотор (effective_end_date бүгд 4712 тул ашиглах боломжгүй)
    CASE WHEN lc.status = 'I'
          AND lc.last_updated_date >= TO_DATE('2025-09-01','YYYY-MM-DD')
          AND lc.last_updated_date <  TO_DATE('2026-08-31','YYYY-MM-DD') + 1 THEN 1 ELSE 0 END is_rem
  FROM tvets_data.lc_license_conditions lc
  JOIN tvets_data.lc_licenses l
    ON l.license_id = lc.license_id AND SYSDATE BETWEEN l.effective_start_date AND l.effective_end_date
),
agg AS (
  SELECT c.institution_id, c.education_field_id,
    SUM(is_prev) prev_all, SUM(CASE WHEN education_level = 'TECHNICAL' THEN is_prev END) prev_tech, SUM(CASE WHEN education_level = 'PROFESSIONAL' THEN is_prev END) prev_prof,
    SUM(is_new)  new_all,  SUM(CASE WHEN education_level = 'TECHNICAL' THEN is_new  END) new_tech,  SUM(CASE WHEN education_level = 'PROFESSIONAL' THEN is_new  END) new_prof,
    SUM(is_rem)  rem_all,  SUM(CASE WHEN education_level = 'TECHNICAL' THEN is_rem  END) rem_tech,  SUM(CASE WHEN education_level = 'PROFESSIONAL' THEN is_rem  END) rem_prof,
    SUM(CASE WHEN is_accreditation = 'Y' AND status = 'A' THEN 1 END) accr_all,
    MAX(expired_date) expired_date
  FROM cond c
  GROUP BY c.institution_id, c.education_field_id
)
SELECT o.*,
  bi.index_name_general broad_field_name, bi.index_code, bi.index_name,
  CAST(NULL AS VARCHAR2(20)) qual_level,            -- ❓ Мэргэшлийн түвшин (III-IV): эх сурвалж олдоогүй
  a.prev_all, a.prev_tech, NULL prev_tech_15, NULL prev_tech_3, a.prev_prof, NULL prev_prof_1, NULL prev_prof_3,   -- ❓ хугацаа: PROGRAM_DURATION бүгд хоосон
  a.new_all,  a.new_tech,  NULL new_tech_15,  NULL new_tech_3,  a.new_prof,  NULL new_prof_1,  NULL new_prof_3,
  a.rem_all,  a.rem_tech,  NULL rem_tech_15,  NULL rem_tech_3,  a.rem_prof,  NULL rem_prof_1,  NULL rem_prof_3,
  a.prev_all + a.new_all - a.rem_all tot_all,
  NVL(a.prev_tech,0) + NVL(a.new_tech,0) - NVL(a.rem_tech,0) tot_tech, NULL tot_tech_15, NULL tot_tech_3,
  NVL(a.prev_prof,0) + NVL(a.new_prof,0) - NVL(a.rem_prof,0) tot_prof, NULL tot_prof_1, NULL tot_prof_3,
  NULL shift_day, NULL shift_night, NULL shift_hosmog, NULL shift_employment,   -- ❓ ACADEMIC_SHIFT бүгд хоосон
  a.expired_date,
  a.accr_all, NULL accr_intl, NULL accr_dom                                      -- ❓ олон улсын / дотоодын ялгах талбар олдоогүй
FROM agg a
JOIN org o ON o.organization_id = a.institution_id
JOIN tvets_data.bs_index bi ON bi.id = a.education_field_id
ORDER BY o.legal_name, bi.index_code
) GROUP BY organization_id, index_code HAVING COUNT(*) > 1);
prompt ### T3 per group
SELECT is_pk, is_vocational, is_profesional_org, is_other_org, COUNT(DISTINCT organization_id) orgs, SUM(tot_all) tot FROM (
WITH org AS (            -- V_REPORT_..._2026 нэг байгууллагад 2 мөр өгөх тохиолдол бий (Багануур) -> GROUP BY-аар нэг мөр болгоно
  SELECT organization_id, MAX(legal_name) legal_name,
         MAX(is_pk) is_pk, MAX(is_vocational) is_vocational, MAX(is_profesional_org) is_profesional_org, MAX(is_other_org) is_other_org,
         MAX(government_property_full) government_property_full, MAX(government_included) government_included,
         MAX(government_property_cooperated) government_property_cooperated, MAX(province_property_full) province_property_full,
         MAX(province_included) province_included, MAX(province_property_cooperated) province_property_cooperated,
         MAX(mn_personal_prorperty) mn_personal_prorperty, MAX(foreign_cooperated_personal) foreign_cooperated_personal,
         MAX(foreign_personal_property) foreign_personal_property
  FROM tvets_data.v_report_organization_summary_2026
  WHERE session_code = '2026020220260305' AND row_type = 'DETAIL'
  GROUP BY organization_id
),
cond AS (                -- идэвхтэй тусгай зөвшөөрлийн нөхцөл, шаардлага (LC_LICENSE_CONDITIONS_INDEX_LIST-ийн логик)
  SELECT l.institution_id, lc.education_field_id, lc.education_level, lc.status, lc.is_accreditation, lc.expired_date,
    -- ТААМАГЛАЛ: өмнөх = хугацаа эхлэхээс өмнө нэмэгдсэн, тэр үед идэвхтэй байсан
    CASE WHEN lc.effective_start_date < TO_DATE('2025-09-01','YYYY-MM-DD')
          AND (lc.status = 'A' OR lc.last_updated_date >= TO_DATE('2025-09-01','YYYY-MM-DD')) THEN 1 ELSE 0 END is_prev,
    -- ТААМАГЛАЛ: шинээр = хугацаан дотор effective_start_date-тэй
    CASE WHEN lc.effective_start_date >= TO_DATE('2025-09-01','YYYY-MM-DD')
          AND lc.effective_start_date <  TO_DATE('2026-08-31','YYYY-MM-DD') + 1 THEN 1 ELSE 0 END is_new,
    -- ТААМАГЛАЛ: хасагдсан = status 'I' болсон, сүүлд засагдсан огноо хугацаан дотор (effective_end_date бүгд 4712 тул ашиглах боломжгүй)
    CASE WHEN lc.status = 'I'
          AND lc.last_updated_date >= TO_DATE('2025-09-01','YYYY-MM-DD')
          AND lc.last_updated_date <  TO_DATE('2026-08-31','YYYY-MM-DD') + 1 THEN 1 ELSE 0 END is_rem
  FROM tvets_data.lc_license_conditions lc
  JOIN tvets_data.lc_licenses l
    ON l.license_id = lc.license_id AND SYSDATE BETWEEN l.effective_start_date AND l.effective_end_date
),
agg AS (
  SELECT c.institution_id, c.education_field_id,
    SUM(is_prev) prev_all, SUM(CASE WHEN education_level = 'TECHNICAL' THEN is_prev END) prev_tech, SUM(CASE WHEN education_level = 'PROFESSIONAL' THEN is_prev END) prev_prof,
    SUM(is_new)  new_all,  SUM(CASE WHEN education_level = 'TECHNICAL' THEN is_new  END) new_tech,  SUM(CASE WHEN education_level = 'PROFESSIONAL' THEN is_new  END) new_prof,
    SUM(is_rem)  rem_all,  SUM(CASE WHEN education_level = 'TECHNICAL' THEN is_rem  END) rem_tech,  SUM(CASE WHEN education_level = 'PROFESSIONAL' THEN is_rem  END) rem_prof,
    SUM(CASE WHEN is_accreditation = 'Y' AND status = 'A' THEN 1 END) accr_all,
    MAX(expired_date) expired_date
  FROM cond c
  GROUP BY c.institution_id, c.education_field_id
)
SELECT o.*,
  bi.index_name_general broad_field_name, bi.index_code, bi.index_name,
  CAST(NULL AS VARCHAR2(20)) qual_level,            -- ❓ Мэргэшлийн түвшин (III-IV): эх сурвалж олдоогүй
  a.prev_all, a.prev_tech, NULL prev_tech_15, NULL prev_tech_3, a.prev_prof, NULL prev_prof_1, NULL prev_prof_3,   -- ❓ хугацаа: PROGRAM_DURATION бүгд хоосон
  a.new_all,  a.new_tech,  NULL new_tech_15,  NULL new_tech_3,  a.new_prof,  NULL new_prof_1,  NULL new_prof_3,
  a.rem_all,  a.rem_tech,  NULL rem_tech_15,  NULL rem_tech_3,  a.rem_prof,  NULL rem_prof_1,  NULL rem_prof_3,
  a.prev_all + a.new_all - a.rem_all tot_all,
  NVL(a.prev_tech,0) + NVL(a.new_tech,0) - NVL(a.rem_tech,0) tot_tech, NULL tot_tech_15, NULL tot_tech_3,
  NVL(a.prev_prof,0) + NVL(a.new_prof,0) - NVL(a.rem_prof,0) tot_prof, NULL tot_prof_1, NULL tot_prof_3,
  NULL shift_day, NULL shift_night, NULL shift_hosmog, NULL shift_employment,   -- ❓ ACADEMIC_SHIFT бүгд хоосон
  a.expired_date,
  a.accr_all, NULL accr_intl, NULL accr_dom                                      -- ❓ олон улсын / дотоодын ялгах талбар олдоогүй
FROM agg a
JOIN org o ON o.organization_id = a.institution_id
JOIN tvets_data.bs_index bi ON bi.id = a.education_field_id
ORDER BY o.legal_name, bi.index_code
) GROUP BY is_pk, is_vocational, is_profesional_org, is_other_org;
spool off
exit
