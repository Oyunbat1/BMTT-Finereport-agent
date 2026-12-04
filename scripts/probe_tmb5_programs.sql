-- ТМБ-5: хугацаа/ээлж/түвшин TVETS_PROGRAMS-д байгаа эсэх. Зөвхөн SELECT, зөвхөн тоо/код.
set sqlformat csv
set feedback off
set pagesize 50000
spool output/tmb5/probe_programs.csv
prompt ### P1 programs profile
SELECT education_level, program_duration, program_years_start, program_years_end, academic_shift, program_status, status, program_scope, COUNT(*) cnt
FROM tvets_data.tvets_programs
GROUP BY education_level, program_duration, program_years_start, program_years_end, academic_shift, program_status, status, program_scope
ORDER BY cnt DESC FETCH FIRST 60 ROWS ONLY;
prompt ### P2 Bayan-Ulgii MBS (9003738) programs by index
SELECT LTRIM(bi.index_code,'0') index_code, p.education_level, p.program_duration, p.program_years_end, p.academic_shift, p.program_status, p.status,
       TO_CHAR(p.effective_start_date,'YYYY-MM-DD') st, TO_CHAR(p.effective_end_date,'YYYY-MM-DD') en, COUNT(*) cnt
FROM tvets_data.tvets_programs p JOIN tvets_data.bs_index bi ON bi.id = p.education_field_id
WHERE p.institution_id = 9003738
GROUP BY LTRIM(bi.index_code,'0'), p.education_level, p.program_duration, p.program_years_end, p.academic_shift, p.program_status, p.status,
         TO_CHAR(p.effective_start_date,'YYYY-MM-DD'), TO_CHAR(p.effective_end_date,'YYYY-MM-DD')
ORDER BY 1, 3;
prompt ### P3 kvot list profile
SELECT education_level, program_duration, qualification_level_name, kvot_status, COUNT(*) cnt
FROM tvets_data.lc_enrollment_kvots_list
GROUP BY education_level, program_duration, qualification_level_name, kvot_status ORDER BY cnt DESC FETCH FIRST 30 ROWS ONLY;
spool off
exit
