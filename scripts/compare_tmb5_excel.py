"""ТМБ-5: Excel ↔ DB (v4) сургууль × индексээр тулгана.
DB тал: scripts/compare_tmb5_school.sql-ийн spool (output/tmb5/compare_school.csv).
Ажиллуулах: python3.14 scripts/compare_tmb5_excel.py  → output/tmb5/compare_excel.md
"""
import csv, difflib, re
from collections import defaultdict
from pathlib import Path
from openpyxl import load_workbook

ROOT = Path(__file__).resolve().parent.parent
XLSX = next((ROOT / "input").glob("*.xlsx"))
SHEET = "З-ТМБ-5 тусгай зөвшөөрөл"
DB_CSV = ROOT / "output" / "tmb5" / "compare_school.csv"
OUT = ROOT / "output" / "tmb5" / "compare_excel.md"
# Excel багана (0-ээс) → DB багана. G=6 ... (layout: G бүгд, H тех, I 1.5, J 3, K мэрг, L 1, M 3, N шинэ, U хасагдсан, AB нийт)
COLS = {"PREV_ALL": 6, "PREV_TECH_15": 8, "PREV_TECH_3": 9, "PREV_PROF_1": 11, "PREV_PROF_3": 12,
        "NEW_ALL": 13, "REM_ALL": 20, "TOT_ALL": 27}
ABBR = [("мбс", "мэргэжлийн боловсролын сургууль"), ("пк", "политехник коллеж"), ("мсүт", "мэргэжил сургалт үйлдвэрлэлийн төв")]


def norm(name):
    s = re.sub(r"^\s*\d+\.\s*", "", str(name)).lower().replace("\n", " ")
    s = re.sub(r"[\"'«»“”]", "", s)
    for a, b in ABBR:
        s = re.sub(rf"\b{a}\b", b, s)
    return re.sub(r"\s+", " ", s).strip()


def num(v):
    try:
        return int(v or 0)
    except (TypeError, ValueError):
        return 0


def code(v):
    return str(v).strip().lstrip("0") if v not in (None, "") else None


# Excel: A-д «N. нэр» гарвал шинэ сургууль (дэд дүнгийн мөр эсвэл эхний индексийн мөр — зарим сургуульд дэд дүнгийн мөр алга);
# C-д код байвал индексийн мөр. 1084-өөс доош «Төрийн/Хувийн» нийлбэр тул уншихгүй
ws = load_workbook(XLSX, data_only=True, read_only=True)[SHEET]
excel, school = defaultdict(dict), None
for r in ws.iter_rows(min_row=17, max_row=1083, max_col=28, values_only=True):
    m = re.match(r"^\s*(\d+)\.", str(r[0] or ""))
    # ижил дугаартай өөр бичлэг (18. «Чинкристал Гэрэгэ» / «Чинкристал Бридж ...») нь нэг сургууль
    if m and not (school and school.split(".")[0].strip() == m.group(1) and code(r[2])):
        school = str(r[0]).replace("\n", " ").strip()
    if school and code(r[2]):
        # 5 индекс Excel-д түвшнээр 2 мөртэй, DB-д индекс бүр 1 мөр (QUAL_LEVEL нийлсэн) → нэмнэ
        prev = excel[school].get(code(r[2]), {})
        excel[school][code(r[2])] = {k: prev.get(k, 0) + num(r[i]) for k, i in COLS.items()}

db, names = defaultdict(dict), {}
if not DB_CSV.exists():
    raise SystemExit(f"{DB_CSV} алга — эхлээд scripts/run.sh compare_tmb5_school.sql ажиллуул")
with open(DB_CSV, encoding="utf-8") as f:
    rows = [l for l in f if not l.startswith("###")]
for r in csv.DictReader(rows):
    names[r["LEGAL_NAME"]] = norm(r["LEGAL_NAME"])
    db[r["LEGAL_NAME"]][code(r["INDEX_CODE"])] = {k: num(r[k]) for k in COLS}

# Excel ↔ DB сургууль: нэрийн төстэй байдал + индексийн жагсаалтын давхцал (Jaccard), нэг-нэгээр, хамгийн өндөр онооноос.
# Нэр ихэвчлэн өөр бичигддэг (ШУТИС ↔ Шинжлэх ухаан, технологийн их сургууль), индекс нь найдвартай
def score(xs, ds):
    a, b = set(excel[xs]), set(db[ds])
    jac = len(a & b) / len(a | b) if a | b else 0
    return 0.4 * difflib.SequenceMatcher(None, norm(xs), names[ds]).ratio() + 0.6 * jac
pairs = sorted(((score(x, d), x, d) for x in excel for d in db), reverse=True)
match, used = {x: None for x in excel}, set()
for sc, x, d in pairs:
    if sc >= 0.35 and match[x] is None and d not in used:
        match[x], _ = d, used.add(d)

out = ["# ТМБ-5: Excel ↔ DB (v4) тулгалт", "",
       f"Excel: {XLSX.name} · DB: {DB_CSV.name}. Тоо = өмнөх бүгд / тех 1.5 / тех 3 / мэрг 1 / мэрг 3 / шинэ / хасагдсан / нийт", ""]
summary = defaultdict(int)
unmatched_db = set(db) - set(filter(None, match.values()))
for xs, ds in match.items():
    if not ds:
        out.append(f"## ❓ {xs} — DB-д таарах сургууль олдсонгүй"); summary["school_missing"] += 1
        continue
    ex, dd = excel[xs], db[ds]
    lines = []
    for c in sorted(set(ex) | set(dd)):
        e, d = ex.get(c), dd.get(c)
        if e is None:
            lines.append(f"| {c} | — | {list(d.values())} | зөвхөн DB-д |"); summary["only_db"] += 1
        elif d is None:
            lines.append(f"| {c} | {list(e.values())} | — | зөвхөн Excel-д |"); summary["only_excel"] += 1
        elif e != d:
            diff = ", ".join(f"{k} {e[k]}→{d[k]}" for k in COLS if e[k] != d[k])
            lines.append(f"| {c} | {list(e.values())} | {list(d.values())} | {diff} |"); summary["value_diff"] += 1
        else:
            summary["same"] += 1
    if lines:
        se, sd = sum(v["PREV_ALL"] for v in ex.values()), sum(v["PREV_ALL"] for v in dd.values())
        out += [f"## {xs} → {ds} (оноо {score(xs, ds):.2f}; өмнөх: Excel {se}, DB {sd})", "",
                "| Индекс | Excel | DB | Зөрүү |", "|---|---|---|---|", *lines, ""]
for ds in sorted(unmatched_db):
    out.append(f"## ❓ DB-ийн «{ds}» Excel-д таараагүй"); summary["db_school_unmatched"] += 1
out[3:3] = ["## Дүн", "", *[f"- {k}: {v}" for k, v in summary.items()], ""]
OUT.write_text("\n".join(out), encoding="utf-8")
print(OUT, dict(summary))
