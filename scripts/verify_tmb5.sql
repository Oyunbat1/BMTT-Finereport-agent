set sqlformat csv
set feedback off
set pagesize 50000
spool output/tmb5/verify_orgs.csv
prompt ### V1 per org
SELECT CASE WHEN is_vocational=1 AND (government_property_full=1 OR government_included=1 OR government_property_cooperated=1 OR province_property_full=1 OR province_included=1 OR province_property_cooperated=1) THEN '1 Төрийн МБС'
 WHEN is_vocational=1 AND (mn_personal_prorperty=1 OR foreign_cooperated_personal=1 OR foreign_personal_property=1) THEN '2 Хувийн МБС'
 WHEN is_pk=1 AND (government_property_full=1 OR government_included=1 OR government_property_cooperated=1 OR province_property_full=1 OR province_included=1 OR province_property_cooperated=1) THEN '3 Төрийн ПК'
 WHEN is_pk=1 AND (mn_personal_prorperty=1 OR foreign_cooperated_personal=1 OR foreign_personal_property=1) THEN '4 Хувийн ПК'
 WHEN (is_profesional_org=1 OR is_other_org=1) AND (government_property_full=1 OR government_included=1 OR government_property_cooperated=1 OR province_property_full=1 OR province_included=1 OR province_property_cooperated=1) THEN '5 Төрийн бусад'
 ELSE 'X БҮЛЭГГҮЙ' END grp, organization_id, legal_name, MAX(mode_id) mode_id, MAX(organization_property_id) prop_id, COUNT(*) n_index, SUM(prev_all) prev_, SUM(new_all) new_, SUM(rem_all) rem_, SUM(tot_all) tot_ FROM (
WITH org AS (            -- v2: байгууллагын ангилал HR_ORGANIZATIONS-оос (V_REPORT_..._2026 session-д зөвхөн 42 сургууль байсан, тусгай зөвшөөрөлтэй нь 70)
  SELECT organization_id, legal_name,
    -- ангиллын логик V_REPORT_ORGANIZATION_SUMMARY_2026-аас яг хуулсан
    CASE WHEN mode_id = 'POLYTECHNIC'  THEN 1 END is_pk,
    CASE WHEN mode_id = 'VOCATIONAL'   THEN 1 END is_vocational,
    CASE WHEN mode_id = 'PROFESSIONAL' THEN 1 END is_profesional_org,
    CASE WHEN mode_id = 'OTHERS'       THEN 1 END is_other_org,
    CASE WHEN organization_property_id IN ('102','1005') THEN 1 END government_property_full,
    CASE WHEN organization_property_id = '1006'          THEN 1 END government_included,
    CASE WHEN organization_property_id IN ('104','502')  THEN 1 END government_property_cooperated,
    CASE WHEN organization_property_id IN ('204','202')  THEN 1 END province_property_full,
    CASE WHEN organization_property_id IN ('203','1015') THEN 1 END province_included,
    CASE WHEN organization_property_id = '1016'          THEN 1 END province_property_cooperated,
    CASE WHEN organization_property_id IN ('501','1004') THEN 1 END mn_personal_prorperty,
    CASE WHEN organization_property_id = '502'           THEN 1 END foreign_cooperated_personal,
    CASE WHEN organization_property_id = '503'           THEN 1 END foreign_personal_property,
    mode_id, organization_property_id
  FROM (
    SELECT h.*, ROW_NUMBER() OVER (PARTITION BY h.organization_id
                                   ORDER BY h.effective_end_date DESC, h.effective_start_date DESC) rn   -- ТААМАГЛАЛ: хамгийн сүүлийн хувилбар = одоогийн
    FROM tvets_data.hr_organizations h
  ) WHERE rn = 1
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
  bi.index_name_general broad_field_name, LTRIM(bi.index_code, '0') index_code, bi.index_name,  -- Excel-д эхний 0-гүй (021306 -> 21306)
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
) GROUP BY CASE WHEN is_vocational=1 AND (government_property_full=1 OR government_included=1 OR government_property_cooperated=1 OR province_property_full=1 OR province_included=1 OR province_property_cooperated=1) THEN '1 Төрийн МБС'
 WHEN is_vocational=1 AND (mn_personal_prorperty=1 OR foreign_cooperated_personal=1 OR foreign_personal_property=1) THEN '2 Хувийн МБС'
 WHEN is_pk=1 AND (government_property_full=1 OR government_included=1 OR government_property_cooperated=1 OR province_property_full=1 OR province_included=1 OR province_property_cooperated=1) THEN '3 Төрийн ПК'
 WHEN is_pk=1 AND (mn_personal_prorperty=1 OR foreign_cooperated_personal=1 OR foreign_personal_property=1) THEN '4 Хувийн ПК'
 WHEN (is_profesional_org=1 OR is_other_org=1) AND (government_property_full=1 OR government_included=1 OR government_property_cooperated=1 OR province_property_full=1 OR province_included=1 OR province_property_cooperated=1) THEN '5 Төрийн бусад'
 ELSE 'X БҮЛЭГГҮЙ' END, organization_id, legal_name ORDER BY 1, 3;
prompt ### V2 org x index
SELECT organization_id, index_code FROM (
WITH org AS (            -- v2: байгууллагын ангилал HR_ORGANIZATIONS-оос (V_REPORT_..._2026 session-д зөвхөн 42 сургууль байсан, тусгай зөвшөөрөлтэй нь 70)
  SELECT organization_id, legal_name,
    -- ангиллын логик V_REPORT_ORGANIZATION_SUMMARY_2026-аас яг хуулсан
    CASE WHEN mode_id = 'POLYTECHNIC'  THEN 1 END is_pk,
    CASE WHEN mode_id = 'VOCATIONAL'   THEN 1 END is_vocational,
    CASE WHEN mode_id = 'PROFESSIONAL' THEN 1 END is_profesional_org,
    CASE WHEN mode_id = 'OTHERS'       THEN 1 END is_other_org,
    CASE WHEN organization_property_id IN ('102','1005') THEN 1 END government_property_full,
    CASE WHEN organization_property_id = '1006'          THEN 1 END government_included,
    CASE WHEN organization_property_id IN ('104','502')  THEN 1 END government_property_cooperated,
    CASE WHEN organization_property_id IN ('204','202')  THEN 1 END province_property_full,
    CASE WHEN organization_property_id IN ('203','1015') THEN 1 END province_included,
    CASE WHEN organization_property_id = '1016'          THEN 1 END province_property_cooperated,
    CASE WHEN organization_property_id IN ('501','1004') THEN 1 END mn_personal_prorperty,
    CASE WHEN organization_property_id = '502'           THEN 1 END foreign_cooperated_personal,
    CASE WHEN organization_property_id = '503'           THEN 1 END foreign_personal_property,
    mode_id, organization_property_id
  FROM (
    SELECT h.*, ROW_NUMBER() OVER (PARTITION BY h.organization_id
                                   ORDER BY h.effective_end_date DESC, h.effective_start_date DESC) rn   -- ТААМАГЛАЛ: хамгийн сүүлийн хувилбар = одоогийн
    FROM tvets_data.hr_organizations h
  ) WHERE rn = 1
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
  bi.index_name_general broad_field_name, LTRIM(bi.index_code, '0') index_code, bi.index_name,  -- Excel-д эхний 0-гүй (021306 -> 21306)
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
) ORDER BY 1, 2;
spool off
exit
