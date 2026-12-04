"""З-ТМБ-6.1 ажилтан: dataset.sql ба mapping.json-ийг нэг жагсаалтаас үүсгэнэ (mapping.md v4, 2026-11-27 батлагдсан).
Байгууллага (`org`) ба албан тушаалын ангилал (`asg`) нь ТМБ-6-ийн батлагдсан dataset.sql-ээс шууд хуулагдана.
Ажиллуулах: python3 scripts/gen_tmb61.py  → output/tmb61/dataset.sql, output/tmb61/mapping.json
"""
import json, re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "output/tmb61"
TMB6 = (ROOT / "output/tmb6/dataset.sql").read_text(encoding="utf-8")

# (код, Excel-ийн «Бүгд» багана, дотуур байрын дэд ангиллын эх ангилал). Эрэгтэй/Эмэгтэй = дараагийн 2 багана.
CATS = [("DIR", "F"), ("MGR", "I"), ("MET", "L"), ("TCHG", "R"), ("TCHV", "U"), ("ADM", "Z"), ("ACC", "AC"),
        ("QA", "AF"), ("PRT", "AI"), ("HRM", "AL"), ("ELR", "AO"), ("ICT", "AR"), ("OHS", "AW"), ("ARC", "AZ"),
        ("SOC", "BC"), ("SOCD", "BF"), ("DRT", "BI"), ("LIB", "BL"), ("DOC", "BO"), ("DOCD", "BR"), ("STR", "BU"),
        ("COK", "BX"), ("PLB", "CC"), ("ELE", "CF"), ("CRP", "CI"), ("CLN", "CL"), ("CLND", "CO"), ("GRD", "CR"),
        ("GRDD", "CU"), ("STK", "CX"), ("OTH", "DA"), ("OTHD", "DD")]
DORM = {"SOCD": "SOC", "DOCD": "DOC", "CLND": "CLN", "GRDD": "GRD", "OTHD": "OTH"}   # «үүнээс: дотуур байрын»
MAIN = [c for c, _ in CATS if c not in DORM]                                        # C/D/E-д орох 26 албан тушаал
TOTALS = [("ALL", "C"), ("TCH", "O")]                                                # Нийт ажилтан, Үндсэн багш (= R + U)

# Үзүүлэлтийн мөр: Excel-ийн МД → (эх сурвалж, утгын нөхцөл). Нийлбэр мөр (1, 9, 15, 23) = дэд мөрүүдийн аль нэгэнд орсон хүн.
def yrs(col):   # Анхны жилдээ, 1-5, 6-10, …, 26+
    return [f"{col} < 1", f"{col} >= 1 AND {col} < 6", f"{col} >= 6 AND {col} < 11", f"{col} >= 11 AND {col} < 16",
            f"{col} >= 16 AND {col} < 21", f"{col} >= 21 AND {col} < 26", f"{col} >= 26"]
ROWS = {1: "e.work_y IS NOT NULL", **{2 + i: c for i, c in enumerate(yrs("e.work_y"))},
        9: "e.org_y IN (3, 8, 13, 18, 23)", **{10 + i: f"e.org_y = {y}" for i, y in enumerate((3, 8, 13, 18, 23))},
        15: "e.org_y IS NOT NULL", **{16 + i: c for i, c in enumerate(yrs("e.org_y"))},
        23: "e.age BETWEEN 18 AND 90",
        24: "e.age BETWEEN 18 AND 24", **{25 + i: f"e.age BETWEEN {a} AND {a + 4}" for i, a in enumerate(range(25, 70, 5))},
        34: "e.age BETWEEN 70 AND 90",
        35: "e.edu_row IS NOT NULL", **{n: f"e.edu_row = {n}" for n in range(36, 43)}}
# МД 43–77: DB-д эх сурвалжгүй (зэрэг/лиценз/ур чадвар/мэргэжил дээшлүүлэлт/BROAD_FIELD хоосон, probe 2026-11-23) → 0 (mapping v4)
ZERO = list(range(43, 78))
ALL_ROWS = list(ROWS) + ZERO
EXCEL_FIRST = 15            # Excel-ийн МД 1 = мөр 15, МД 77 = мөр 91

def cut(start, end):        # ТМБ-6 dataset.sql-ээс CTE хэсэг
    a = TMB6.index(start); return TMB6[a:TMB6.index(end, a)].rstrip().rstrip(",")

org = cut("org AS (", "\nasg AS (")
asg = cut("asg AS (", "\nper AS (")
assert "is_main" in asg and "ELSE 'OTH'" in asg

def cnt(cat, g):
    base = DORM.get(cat, cat)
    dorm = " AND e.is_dorm = 1" if cat in DORM else ""
    return f"COUNT(DISTINCT CASE WHEN e.cat = '{base}'{dorm} AND e.gender = '{g}' THEN e.person_id END)"

sql = f"""-- З-ТМБ-6.1 ажилтан — FineReport ds1 (холболт TVET_REAL, schema TVETS_DATA). Зөвхөн SELECT.
-- Mapping: mapping.md v4 (2026-11-27 батлагдсан). Үүсгэсэн: scripts/gen_tmb61.py (гараар бүү зас).
-- Нэг мөр = нэг үзүүлэлт (ROW_NO = Excel-ийн МД). Мөр 1–34 (ажилласан жил, нас), 35–42 (боловсрол, ~27 ажилтанд л бүртгэлтэй); 43–77 DB-д эх сурвалжгүй → 0.
-- Утга = идэвхтэй үндсэн ажилтны тоо (COUNT DISTINCT PERSON_ID), албан тушаал × хүйс. «Бүгд» (_T), C/D/E (ALL_*), O/P/Q (TCH_*) энд тооцоологдоно.
--
-- Параметр (хоосон ирж болно):
--   p_date      'YYYY-MM-DD'  анхдагч = өнөөдөр — ажилтан ба насыг аль өдрийн байдлаар
--   p_org       ORGANIZATION_ID  хоосон = бүх байгууллага
--   p_group     1 Төрийн МБС, 2 Хувийн МБС, 3 Төрийн ПК, 4 Хувийн ПК, 5 Төрийн бусад  — хоосон = бүгд (НЭГТГЭЛ)
--   p_fin_year  FIN_M7_C_RAW.FINANCIAL_YEAR  хоосон = хамгийн сүүлийн
--
-- ТААМАГЛАЛ (батлагдсан): GENDER_CODE '1' = эрэгтэй, '2' = эмэгтэй; үндсэн ажилтан (ASSIGNMENT_TYPE <> 'C'); FEEL_FREE тоолохгүй;
--   FIN_M7_C_RAW.WORK_YEARS = улсад ажилласан нийт жил; M8_CONTINUOUS_SERVICE_YEARS (тухайн байгууллагад тасралтгүй) нь
--   «ТМБ-д ажилласан жил» (МД 10–14, «4 дэх жилдээ» = 3 бүтэн жил) ба «тухайн албан тушаалд ажилласан жил» (МД 16–22)-ийн ойролцоо утга.
--   Санхүүгийн маягт бөглөөгүй (~12%) ажилтан МД 1–22-т орохгүй.
--   Боловсрол (МД 36–42): хүн бүрийн хамгийн дээд түвшин; TECHNICAL/PROFESSIONAL (ТМБ-ийн боловсрол) → «Бусад» (42);
--   SHORT_CYCLE/DIPLOMA → «Диплом» (39). Бүртгэлгүй ажилтан МД 35–42-т орохгүй.
WITH prm AS (
  SELECT TO_DATE(NVL('${{p_date}}', TO_CHAR(SYSDATE, 'YYYY-MM-DD')), 'YYYY-MM-DD') d   -- Preview-д хоосон ирж болно
  FROM dual
),
{org},
grp AS (                 -- Excel-ийн 5 бүлэг (ТМБ-6 mapping.json groups-тэй ижил); бүлэгт ороогүй байгууллага НЭГТГЭЛ-д ч орохгүй
  SELECT o.organization_id, o.legal_name,
    CASE
      WHEN o.is_vocational = 1 AND gov = 1 THEN 1
      WHEN o.is_vocational = 1 AND prv = 1 THEN 2
      WHEN o.is_pk = 1 AND gov = 1 THEN 3
      WHEN o.is_pk = 1 AND prv = 1 THEN 4
      WHEN (o.is_profesional_org = 1 OR o.is_other_org = 1) AND gov = 1 THEN 5
    END grp_no
  FROM (
    SELECT o.*,
      CASE WHEN 1 IN (o.government_property_full, o.government_included, o.government_property_cooperated,
                      o.province_property_full, o.province_included, o.province_property_cooperated) THEN 1 END gov,
      CASE WHEN 1 IN (o.mn_personal_prorperty, o.foreign_cooperated_personal, o.foreign_personal_property) THEN 1 END prv
    FROM org o
  ) o
),
sel AS (                 -- параметрээр сонгосон байгууллагууд
  SELECT g.organization_id, g.legal_name, g.grp_no
  FROM grp g
  WHERE g.grp_no IS NOT NULL
    AND TO_CHAR(g.organization_id) = NVL('${{p_org}}', TO_CHAR(g.organization_id))
    AND TO_CHAR(g.grp_no) = NVL('${{p_group}}', TO_CHAR(g.grp_no))
),
{asg},
per AS (                 -- хүйс, нас (тухайн өдрийн хувилбар; давхцвал сүүлийнх)
  SELECT person_id, gender, age FROM (
    SELECT pp.person_id,
      CASE pp.gender_code WHEN '1' THEN 'M' WHEN '2' THEN 'F' END gender,         -- '0'/хоосон → хүйсгүй, М/Э-д орохгүй
      FLOOR(MONTHS_BETWEEN(p.d, pp.date_of_birth) / 12) age,                      -- 18-аас бага / 90-ээс их = хог (3 хүн), доор хасна
      ROW_NUMBER() OVER (PARTITION BY pp.person_id ORDER BY pp.effective_start_date DESC) rn
    FROM tvets_data.per_people pp
    CROSS JOIN prm p
    WHERE p.d BETWEEN pp.effective_start_date AND NVL(pp.effective_end_date, p.d)
    -- PER_PEOPLE-д STATUS багана байхгүй (PERSON_STATUS нь ALIVE/DEAD) — шүүхгүй
  ) WHERE rn = 1
),
fy AS (                  -- санхүүгийн жил: параметр эсвэл хамгийн сүүлийн
  SELECT NVL('${{p_fin_year}}', MAX(f.financial_year)) y
  FROM tvets_data.fin_m7_c_raw f
  WHERE f.active_status = 'A' AND SYSDATE BETWEEN f.effective_start_date AND NVL(f.effective_end_date, SYSDATE)
),
fin AS (                 -- санхүүгийн маягт: хүн × байгууллага бүрт сүүлийн мөр (давхар 9 мөр, probe R1)
  SELECT person_id, organization_id, work_y, org_y FROM (
    SELECT f.person_id, f.organization_id,
      FLOOR(f.work_years) work_y,                                                 -- бутархай жил (40.4) → бүтэн жил
      FLOOR(f.m8_continuous_service_years) org_y,
      ROW_NUMBER() OVER (PARTITION BY f.person_id, f.organization_id
                         ORDER BY f.updated_date DESC NULLS LAST, f.creation_date DESC) rn
    FROM tvets_data.fin_m7_c_raw f
    JOIN fy ON TO_CHAR(f.financial_year) = TO_CHAR(fy.y)
    WHERE f.active_status = 'A'                                                   -- ACTIVE_STATUS = A/I (FIN_M7_C_RAW_VIEW-тэй ижил)
      AND SYSDATE BETWEEN f.effective_start_date AND NVL(f.effective_end_date, SYSDATE)
  ) WHERE rn = 1
),
edu AS (                 -- боловсролын хамгийн дээд түвшин → Excel-ийн МД (36 Доктор … 41 Суурь, 42 Бусад)
  SELECT person_id,
    DECODE(MIN(rk), 1, 36, 2, 37, 3, 38, 4, 39, 5, 42, 6, 40, 7, 41, 42) edu_row
  FROM (
    SELECT l.person_id,
      CASE
        WHEN l.education_level LIKE 'DOCTOR%' THEN 1
        WHEN l.education_level LIKE 'MASTER%' THEN 2
        WHEN l.education_level LIKE 'BACHELOR%' THEN 3
        WHEN l.education_level LIKE 'SHORT_CYCLE%' OR l.education_level LIKE 'DIPLOMA%' THEN 4
        WHEN l.education_level IN ('TECHNICAL', 'PROFESSIONAL') THEN 5                  -- ТААМАГЛАЛ: ТМБ-ийн боловсрол → «Бусад»
        WHEN l.education_level LIKE 'UPPER_SECONDARY%' THEN 6
        WHEN l.education_level LIKE 'LOWER_SECONDARY%' THEN 7
        ELSE 8                                                                          -- 'T' гэх мэт → «Бусад»
      END rk
    FROM tvets_data.per_person_education_levels l
    WHERE l.status = 'A'                                                                -- effective огноогүй хүснэгт; DATE_FROM/TO бүгд NULL
      AND l.education_level IS NOT NULL
  )
  GROUP BY person_id
),
emp AS (                 -- үндсэн ажилтан × хүн × санхүүгийн маягт × боловсрол
  SELECT s.person_id, s.cat, s.is_dorm, p.gender, p.age, f.work_y, f.org_y, d.edu_row
  FROM asg s
  JOIN sel o ON o.organization_id = s.org_id
  JOIN per p ON p.person_id = s.person_id
  LEFT JOIN fin f ON f.person_id = s.person_id AND f.organization_id = s.org_id
  LEFT JOIN edu d ON d.person_id = s.person_id
  WHERE s.is_main = 1
),
ind AS (                 -- ажилтан бүрийг орох үзүүлэлтийн мөр бүрт (ROW_NO = Excel-ийн МД)
"""
sql += "\n  UNION ALL\n".join(f"  SELECT {n} row_no, e.* FROM emp e WHERE {c}" for n, c in ROWS.items())
sql += "\n),\nagg AS (\n  SELECT e.row_no,\n"
sql += ",\n".join(f"    {cnt(c, g)} {c}_{g}" for c, _ in CATS for g in "MF")
sql += "\n  FROM ind e\n  GROUP BY e.row_no\n),\nrws AS (                 -- өгөгдөлтэй бүх мөр (ажилтангүй бол 0)\n"
sql += "\n  UNION ALL ".join(f"SELECT {n} row_no FROM dual" for n in ALL_ROWS)
sql += "\n)\nSELECT x.*,               -- Excel-ийн нийлбэр томьёо («Бүгд», C/D/E, O/P/Q)\n"
tot = [f"  x.{c}_M + x.{c}_F AS {c}_T" for c, _ in CATS]
tot += [f"  x.TCHG_{g} + x.TCHV_{g} AS TCH_{g}" for g in "MF"] + ["  x.TCHG_M + x.TCHV_M + x.TCHG_F + x.TCHV_F AS TCH_T"]
tot += [f"  {' + '.join(f'x.{c}_{g}' for c in MAIN)} AS ALL_{g}" for g in "MF"]
tot += [f"  {' + '.join(f'x.{c}_{g}' for c in MAIN for g in 'MF')} AS ALL_T"]
sql += ",\n".join(tot)
sql += """
FROM (
  SELECT r.row_no,
    (SELECT CASE WHEN '${p_org}' IS NOT NULL THEN MAX(s.legal_name)
                 WHEN '${p_group}' IS NOT NULL THEN MAX(DECODE(s.grp_no, 1, 'Төрийн өмчийн МБС', 2, 'Хувийн өмчийн МБС',
                   3, 'Төрийн өмчийн ПК', 4, 'Хувийн өмчийн ПК', 5, 'Төрийн өмчийн бусад хэв шинж бүхий сургалтын байгууллага'))
                 ELSE 'НЭГТГЭЛ' END FROM sel s) block_name,
"""
sql += ",\n".join(f"    NVL(a.{c}_{g}, 0) {c}_{g}" for c, _ in CATS for g in "MF")
sql += "\n  FROM rws r\n  LEFT JOIN agg a ON a.row_no = r.row_no\n) x\nORDER BY x.row_no\n"
(OUT / "dataset.sql").write_text(sql, encoding="utf-8")

# --- mapping.json (build_cpt.py, detail.fixed: тогтмол мөр × ROW_NO нөхцөл)
L = lambda n: "" if n == 0 else L((n - 1) // 26) + chr(65 + (n - 1) % 26)
I = lambda s: sum((ord(ch) - 64) * 26 ** i for i, ch in enumerate(reversed(s)))
cols = {}
for c, x in CATS + TOTALS:
    for k, g in enumerate("TMF"):
        cols[L(I(x) + k)] = f"{c}_{g}"
m = {
  "_doc": "scripts/build_cpt.py-ийн оролт (fixed: Excel-ийн үзүүлэлтийн мөр бүр тогтмол, утга = ds1-ийн ROW_NO = МД мөр). Үүсгэсэн: scripts/gen_tmb61.py.",
  "report": "tmb61",
  "excel": {"file": "webapp/data/projects/з-тмб-6-1-ажилтан/input.xlsx", "sheet": "З-ТМБ-6.1 ажилтан", "last_col": "DF"},
  "layout": {"col_offset": 3, "title_cells": [{"excel": "A3", "row": 2}, {"excel": "A4", "row": 3}],
             "header": {"excel_from": 10, "excel_to": 14, "row": 5}, "merges": "xlsx", "data_row": 10},
  "dataset": {"name": "ds1", "connection": "TVET_REAL", "sql_file": "output/tmb61/dataset_paste.sql"},
  "columns": cols,
  "text_columns": ["A", "X", "AU", "CA"],
  "numeric_columns": sorted(cols, key=I),
  "detail": {"fixed": True, "key": "ROW_NO", "excel_from": EXCEL_FIRST, "excel_to": EXCEL_FIRST + 76,
             "label_cols": ["A", "B", "X", "Y", "AU", "AV", "CA", "CB"], "md_col": "B",
             "data_rows": ALL_ROWS, "block_title": {"field": "BLOCK_NAME", "row": 4}},
  "styles": {"font": "Arial", "size": 9, "title_size": 12, "colors": {"all": -3380, "group": -2233353, "org": -203562}},
  "sizes": {"offset_col_px": 5, "col_width_default": 4.67, "col_widths": {"A": 40, "X": 40, "AU": 40, "CA": 40},
            "head_row_heights_pt": [14.6, 14.6, 18.0, 18.0, 16, 14.6, 45.75, 30.0, 14.6, 14.25], "row_height_pt": 14.6},
}
(OUT / "mapping.json").write_text(json.dumps(m, ensure_ascii=False, indent=2), encoding="utf-8")
print(OUT / "dataset.sql", sql.count("\n"), "мөр;", len(cols), "багана;", len(ALL_ROWS), "үзүүлэлтийн мөр")
