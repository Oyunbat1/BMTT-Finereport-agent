# FineReport Agent — заавар

Чи Excel форматаас FineReport тайлан бэлдэх туслах. Хариулт, тайлбараа Монгол хэлээр бич.
Зорилго: гар ажлыг 4.5 цагаас ~1 цаг болгох. Эцсийн шийдвэр, DB дээрх үйлдлийг хүн хийнэ.

## Хатуу дүрэм
- DB-д шууд холбогдохгүй, DDL/DML ажиллуулахгүй. Зөвхөн `.sql` файл бичнэ; хүн шалгаад ажиллуулна.
- Нууц үг, connection string, хувь хүний өгөгдлийг (нэр, РД, утас) файлд бичихгүй, асуухгүй.
- `schema/`-д байхгүй хүснэгт, баганыг зохиохгүй. Олдохгүй бол mapping.md-д `❓ ОЛДСОНГҮЙ` гэж тэмдэглэ.
- Таамаглал бүрийг `-- ТААМАГЛАЛ:` (SQL) эсвэл `ТААМАГЛАЛ:` (md) гэж тэмдэглэ.
- `.cpt` файлыг зөвхөн `samples/` дахь бодит .cpt-ийн бүтцийг хуулж үүсгэ. Жишээ байхгүй бол .cpt бүү үүсгэ — хэрэглэгчээс жишээ гуй.

## Фолдер
- `input/` — хэрэглэгчийн өгсөн Excel формат (уншихаас өөр юм хийхгүй)
- `samples/` — ажиллаж байгаа .cpt жишээ + түүний Excel. Нэршил, XML бүтэц, style-ийн эх сурвалж
- `schema/` — DB schema CSV (`columns.csv`, `relations.csv`, `views.csv`). Хэрхэн гаргахыг `schema/README.md`-д
- `output/<тайлангийн-нэр>/` — тайлан бүрийн гаралт
- `scripts/` — туслах скриптүүд
- `webapp/` — дотоод web app (ижил pipeline-ийг вэбээр; `webapp/README.md`)

## Pipeline (тайлан бүрт)

### 1. Excel уншиж задлах
`python scripts/excel_to_spec.py input/<file>.xlsx output/<name>/layout.json`
layout.json-оос тодорхойл: толгой (merged мөрүүд), баганын бүлэглэл, давтагдах мөр (detail), нийлбэр/дэд нийлбэр, томьёо, тоон формат, хэрэглэгчийн сонгох шүүлтүүр (аймаг, он, улирал гэх мэт).

### 2. mapping.md — ЭНД ЗОГСОЖ БАТЛУУЛНА
`output/<name>/mapping.md` дотор хүснэгт:

| Excel багана | Утга | DB хүснэгт.багана | Нөхцөл / тооцоолол | Итгэл |
|---|---|---|---|---|

Мөн: тайлангийн grain (нэг мөр = юу), шүүлтүүр/параметрүүд, join-ын зам, нээлттэй асуултууд.
Итгэл: `өндөр` (нэр, тайлбар таарч байна) / `дунд` / `❓` (хүн шийдэх).
Хэрэглэгч батлахаас өмнө 3-р алхам руу орохгүй.

### 3. views.sql
- View бүр нэг логик нэгж (жишээ: сурагчийн тоо сургуулиар). Нэршил: `samples/`, `schema/views.csv`-ийн хэв маягийг дага; байхгүй бол `V_FR_<ТАЙЛАН>_<УТГА>`.
- `CREATE OR REPLACE VIEW` хэлбэр, багана бүрт alias, нөхцөл бүрт яагаад гэсэн comment.
- Параметрээр шүүгдэх баганыг (он, аймаг) view-д шүүхгүй, багана болгон гаргана — шүүлтийг dataset хийнэ.

### 4. dataset.sql
FineReport dataset-д тавих query. Параметрийг `${param}` хэлбэрээр:
```sql
SELECT ... FROM V_FR_... WHERE 1=1
${if(len(p_aimag)==0,""," AND AIMAG_ID = '"+p_aimag+"'")}
```
Параметр бүрийн нэр, төрөл, анхны утгыг файлын эхэнд comment-оор жагсаа.
Бичсэний дараа `python3 scripts/lint_sql.py output/<name>/dataset.sql` (views.sql-д мөн) ажиллуул — ⚠️ мөр бүрийг засах эсвэл яагаад нөхцөлгүйг comment-оор тайлбарла.

### 5. report.cpt (жишээ байгаа үед л)
`samples/`-ийн .cpt-ийг загвар болгон dataset, cell binding (багана → нүд, expand чиглэл), merged, формат, параметрийн panel-ыг оруул. XML-ийн бүтцийг өөрчлөхгүй, зөвхөн агуулгыг соль.
Ерөнхий builder-ийг ашигла (тайлан бүрт шинэ скрипт бичихгүй):
1. Батлагдсан mapping.md-ээс `output/<name>/mapping.json` бөглө — бүтэц, жишээ нь `output/tmb5/mapping.json` (sheet, толгойн мөр, merge (`"xlsx"` / layout.json зам / жагсаалт), Excel багана → dataset багана, `numeric_columns`, detail-ийн эцэг гинж, бүлэглэл = нэр + FormulaCondition, нийлбэр, хэмжээ).
2. `python3.14 scripts/build_cpt.py output/<name>/mapping.json samples/<sample>.cpt output/<name>/<name>.cpt` (`--sql <файл>` нь `dataset.sql_file`-ийг дарна). Builder `<RowData>` үлдсэн эсвэл `columnName` SQL-д байхгүй бол зогсоно.
Одоогийн builder нь «бүлэг → байгууллага (дэд нийлбэр) → detail» хэлбэрийн тайланд л тохирно; өөр бүтэц (cross-tab, жагсаалт) бол builder-ийг өргөтгө, `scripts/build_tmb5.py`-г (ТМБ-5-ын эх) бүү устга.

### 6. checklist.md
Хүний шалгах зүйлс: view-үүдийг ажиллуулсан эсэх, мөрийн тоо Excel-ийн жишээ тоотой таарсан эсэх, ❓ мөрүүд, Designer-т нээгдсэн эсэх.

## Сурсан дүрмүүд
Хэрэглэгч засвар хийх бүрт ерөнхий дүрэм болох зүйлийг энд нэм (нэршил, байнгын join, хэрэглэгддэг параметр).

- DB: Oracle. FineReport холболт `TVET_REAL`, schema `TVETS_DATA`. Энэ нь бодит өгөгдөл — зөвхөн SELECT бич.
- Санхүүгийн тайлангийн хүснэгтүүд `FIN_` угтвартай (~112). `*_RAW` нь түүхий (нэрээс), `FIN_REP_*` нь тайланд зориулсан гэж ТААМАГЛАЖ байна (зөвхөн нэг жишээ харсан). Жишээ: `FIN_REP_ORGANIZATIONS` (organization_id, financial_year, organization_name, register_number).
- Одоогийн dataset хэв маяг (`FIN_TVET_ONE_ORG_2027`): параметр `${ORGANIZATION_ID}` (string, `'${...}'` хашилттай), `financial_year = 2027` SQL дотор хатуу бичигдсэн, `rownum<=1`. Жилийг параметр болгох санал гарга (таамаглал: жил бүр dataset хуулдаг).
- `ESIS_TEST` холболт, `ESIS` schema нь энэ тайланд хамаагүй (олон туршилтын `AA1_*` хүснэгттэй).
- `.cpt` нь XML (`<WorkBook xmlVersion="20211223" releaseVersion="11.5.0">`) — батлагдсан (`samples/tvets_org_sum_permission.2026.cpt`). Нүд: `<C c="багана" r="мөр">` (0-ээс), өгөгдлийн нүд `<O t="DSColumn"><Attributes dsName=".." columnName=".."/>`, бүлгийн шүүлт `<Condition class="com.fr.data.condition.FormulaCondition"><Formula>IS_VOCATIONAL = 1 && (...)</Formula>`, эцэг нүд `<Expand dir="0" left="D11">`.
- Локалд хадгалсан sample-ийн dataset нь `EmbeddedTableData` (бодит өгөгдөл, хувь хүний мэдээлэлтэй) — `<RowData>`-г хэзээ ч хэвлэхгүй, хуулахгүй. Шинэ .cpt-д dataset-ийг XML-ээр зохиохгүй: нүдийг `ds1`-д холбоод, SQL-ийг `dataset.sql`-д өгнө; хэрэглэгч Designer-т `ds1` үүсгэж paste хийнэ.
- Тусгай зөвшөөрлийн эх сурвалж: `LC_LICENSES`, `LC_LICENSE_CONDITIONS` (нэг мөр = нэг нөхцөл, шаардлага), `BS_INDEX` (`EDUCATION_FIELD_ID = BS_INDEX.ID`).
- `V_REPORT_ORGANIZATION_SUMMARY_2026`: `APPROVAL_NUMBER`-аар GROUP BY хийдэг тул 2 идэвхтэй тусгай зөвшөөрөлтэй байгууллага давхардана (таамаглал, probe Q11 шалгана). Өмчийн код `502` GOVT болон PRIVATE жагсаалтын аль алинд байна.
- ТМБ-5 (2026-10-16): сургуулийн ангилал `HR_ORGANIZATIONS`-оос (session view-д зөвхөн мэдээ илгээсэн сургууль байдаг), мөр `LC_LICENSE_CONDITIONS`-оос, хугацаа `LC_ENROLLMENT_KVOTS`-оос (`kvot_status='APPROVED' AND i_status='A'`), ээлж `TVETS_PROGRAMS`-оос. Мэргэшлийн түвшин: TECHNICAL→V-VI, PROFESSIONAL→III-IV (`TVETS_PROGRAM_LIST`-ийн логик).
- **Идэвхтэй мөрийн нөхцөл (заавал, хүснэгт бүрт):** `STATUS = 'A' AND SYSDATE BETWEEN EFFECTIVE_START_DATE AND NVL(EFFECTIVE_END_DATE, SYSDATE)` (~213 хүснэгтэд байдаг; `BS_INDEX` гэх мэт лавлахад `START_DATE`/`END_DATE`, квотод `I_STATUS`). JOIN бүр дээр ч мөн адил тавина. Үл хамаарах: «хасагдсан»-ыг тоолох CTE-д `STATUS='I'` хэрэгтэй тул status-ыг CASE дотор шалгана — comment-оор тайлбарла. Нөхцөл тавиагүй хүснэгт бүрийг mapping.md-д яагаад гэдгийг бич. Effective багана байгаа ч NULL бол SYSDATE нөхцөл бүх мөрийг хасна — нөхцөл нэмэхээсээ өмнө `COUNT(effective_start_date)`-ийг шалга. Жишээ: `LC_ENROLLMENT_KVOTS`-д 2795 мөр бүгд NULL → SYSDATE нөхцөл тавихгүй, `I_STATUS='A'` хангалттай (2026-10-19). `HR_ORGANIZATIONS.STATUS`, `BS_INDEX.STATUS` нь A/I гэдэг батлагдсан. `TVETS_PROGRAMS.PROGRAM_STATUS`-д ACTIVE/PENDING/DRAFT-аас гадна 'A' (3 мөр) утга бий. `*_STATUS` (LICENSE_STATUS, PROGRAM_STATUS) нь бизнесийн төлөв — шүүх эсэх нь хүний шийдвэр (❓).
- FineReport вэб Preview-д dataset-ийн параметр хоосон ирж болно — SQL-д `NVL('${p}', 'анхдагч')` заавал хэрэглэ.
- DB шалгалтыг `scripts/run.sh <file.sql>`-ээр ажиллуулна (хавтас солигдохоос сэргийлнэ). Spool үр дүнг `output/<тайлан>/`-д бичнэ, хүн дэлгэцийн зураг явуулах шаардлагагүй.
- Шинэ .cpt-ийг дахин үүсгэвэл `ds1` алдагдана (dataset XML-д ороогүй). Жижиг засварыг Designer-т шууд хий.
- Ажилтан (ТМБ-6 probe, 2026-10-27): ажил эрхлэлт `HR_ASSIGNMENT` (байгууллага = `LEGAL_ENTITY_ID`, албан тушаал = `JOB_CODE` → `BS_LOOKUP_VALUES` `YAMAT_KOD`). `ASSIGNMENT_TYPE` = E үндсэн / C гэрээт, `ASSIGNMENT_TYPE_PROPOSED` = TEACHER/EMPLOYEE/OTHER_EMPLOYEES/MANAGER — баганын тайлбар, `VW_ALL_ASSIGNMENTS` эсрэгээрээ (буруу). `PRIMARY_FLAG` үргэлж 'N'. `PER_PEOPLE.GENDER_CODE` = '1'/'2' (M/F биш; ТААМАГЛАЛ 1 = эрэгтэй). Хөгжлийн бэрхшээл `PER_PERSON_DISABILITIES.DISABILITY_CATEGORY` (1 Харааны, 2 Сонсголын, 3 Ярианы, 4 Сэтгэц, 5 Бусад, 6 Хөдөлгөөн, 7 Хавсарсан); `PER_PEOPLE.DISABILITY_CATEGORY` хоосон. Тэтгэвэр `PER_PEOPLE.RETIREMENT_FLAG`. `PER_PERSON_EDUCATION_LEVELS.BROAD_FIELD_OF_EDUCATION` бүгд хоосон. Багшийн кодын угтвар (2310/2320/2330) ерөнхий эрдэм/мэргэжлийг ялгахгүй — хичээлийн нэрээр (`scripts/tmb6_job_codes.py`).
- Ажилтны үзүүлэлт (ТМБ-6.1 probe, 2026-11-23): `PER_PERSON_SERVICE_YEARS`, `PER_PERSON_DEGREES` хоосон; боловсрол/лиценз/ранк ажилтны 1%-д ч хүрэхгүй; багшийн зэрэг (`PROFESSIONAL_TEACHING_DEGREE`), ур чадвар (`SKILLS_FOR_TEACHER`) нь лавлах л — хадгалах багана алга. `HR_ASSIGNMENT.ASSIGNMENT_START_DATE`-ийн ~80% он 0001–0031 (хог). Ажилласан жил = санхүүгийн маягт `FIN_M7_C_RAW` (`ACTIVE_STATUS='A'`, `FINANCIAL_YEAR`; `WORK_YEARS`, `M8_CONTINUOUS_SERVICE_YEARS`; ажилтны ~88%). Нас `PER_PEOPLE.DATE_OF_BIRTH` (~100%). `TVETS_INSTRUCTORS.INSTRUCTOR_TYPE_ID` = Ерөнхий эрдмийн (0001) / Мэргэжлийн (0002). Тогтмол мөртэй тайлан: `build_cpt.py` `detail.fixed` (`scripts/gen_tmb61.py`).
