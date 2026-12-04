-- ТМБ-5 (тусгай зөвшөөрөл) бэлтгэл шалгалт. Зөвхөн SELECT, зөвхөн тоо/код (хувь хүний мэдээлэлгүй).
-- Ажиллуулах: scripts/run.sh probe_tmb5.sql
set sqlformat csv
set feedback off
set pagesize 50000
spool schema/probe_tmb5.csv
prompt ### Q1 conditions profile
SELECT education_level, program_duration, academic_shift, program_type_id, license_type, is_accreditation,
       status, license_condition_status, effective_latest_change, COUNT(*) cnt
FROM tvets_data.lc_license_conditions
GROUP BY education_level, program_duration, academic_shift, program_type_id, license_type, is_accreditation,
         status, license_condition_status, effective_latest_change
ORDER BY cnt DESC;
prompt ### Q2 education_level lookup
SELECT lookup_type, lookup_code, meaning FROM tvets_data.bs_lookup_values
WHERE lookup_type = 'EDUCATION_LEVEL' ORDER BY lookup_code;
prompt ### Q3 academic shifts
SELECT academic_shift, academic_shift_name, status FROM tvets_data.tvets_academic_shifts;
prompt ### Q4 program types
SELECT program_type_id, program_type_code, program_type_name, status FROM tvets_data.lc_program_types;
prompt ### Q5 condition date profile
SELECT TO_CHAR(effective_start_date,'YYYY-MM') start_ym, TO_CHAR(effective_end_date,'YYYY-MM') end_ym, status, COUNT(*) cnt
FROM tvets_data.lc_license_conditions
GROUP BY TO_CHAR(effective_start_date,'YYYY-MM'), TO_CHAR(effective_end_date,'YYYY-MM'), status ORDER BY 1,2;
prompt ### Q6 versions per condition
SELECT versions, COUNT(*) conditions FROM
 (SELECT license_condition_id, COUNT(*) versions FROM tvets_data.lc_license_conditions GROUP BY license_condition_id)
GROUP BY versions ORDER BY 1;
prompt ### Q7 license status profile
SELECT license_status, status, effective_latest_change,
       CASE WHEN SYSDATE BETWEEN effective_start_date AND effective_end_date THEN 'CURRENT' ELSE 'OLD' END cur, COUNT(*) cnt
FROM tvets_data.lc_licenses
GROUP BY license_status, status, effective_latest_change,
         CASE WHEN SYSDATE BETWEEN effective_start_date AND effective_end_date THEN 'CURRENT' ELSE 'OLD' END
ORDER BY cnt DESC;
prompt ### Q8 active licenses per institution
SELECT n_active, COUNT(*) institutions FROM
 (SELECT institution_id, COUNT(*) n_active FROM tvets_data.lc_licenses WHERE effective_end_date > SYSDATE GROUP BY institution_id)
GROUP BY n_active ORDER BY 1;
prompt ### Q9 session orgs vs orgs with conditions
SELECT o.session_code, COUNT(DISTINCT o.organization_id) orgs, COUNT(DISTINCT lc.institution_id) orgs_with_conditions
FROM tvets_data.org_fd_organizations o
LEFT JOIN tvets_data.lc_license_conditions lc ON lc.institution_id = o.organization_id AND lc.status = 'A'
GROUP BY o.session_code ORDER BY 1;
prompt ### Q10 qualification names
SELECT qualification_name, COUNT(*) cnt FROM tvets_data.bs_index_qualification
GROUP BY qualification_name ORDER BY cnt DESC FETCH FIRST 30 ROWS ONLY;
prompt ### Q11 duplicate source in V_REPORT_ORGANIZATION_SUMMARY_2026
SELECT institution_id, COUNT(*) active_licenses, COUNT(DISTINCT REGEXP_SUBSTR(comments,'[0-9]+/[0-9]+')) approval_numbers
FROM tvets_data.lc_licenses WHERE effective_end_date > SYSDATE
GROUP BY institution_id HAVING COUNT(DISTINCT REGEXP_SUBSTR(comments,'[0-9]+/[0-9]+')) > 1;
spool off
exit
