"""SQL дахь хүснэгт бүр идэвхтэй мөрийн нөхцөлтэй эсэхийг шалгана (schema/columns.csv-ээс).
Хүснэгтэд STATUS / EFFECTIVE_*_DATE (эсвэл START_DATE/END_DATE, I_STATUS) байгаа бол
тухайн alias-аар (alias байхгүй бол баганын нэрээр) нөхцөл бичигдсэн эсэхийг харна.
Ажиллуулах: python3 scripts/lint_sql.py output/<тайлан>/dataset.sql
"""
import csv, re, sys
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CHECKS = [("STATUS", "I_STATUS"), ("EFFECTIVE_END_DATE", "END_DATE"), ("EFFECTIVE_START_DATE", "START_DATE")]
KEYWORDS = {"ON", "WHERE", "JOIN", "LEFT", "RIGHT", "INNER", "CROSS", "GROUP", "ORDER", "UNION", "AND"}

cols = defaultdict(set)
with open(ROOT / "schema" / "columns.csv", encoding="utf-8") as f:
    for r in csv.DictReader(f):
        if r.get("TABLE_NAME") and r.get("COLUMN_NAME"):
            cols[r["TABLE_NAME"].upper()].add(r["COLUMN_NAME"].upper())

sql = Path(sys.argv[1]).read_text(encoding="utf-8")
code = re.sub(r"--[^\n]*", "", sql).upper()  # comment доторх нэрийг тооцохгүй
bad = 0
for m in re.finditer(r"\b(?:FROM|JOIN)\s+(?:TVETS_DATA\.)?([A-Z_][A-Z0-9_]*)(?:\s+([A-Z_][A-Z0-9_]*))?", code):
    table, alias = m.group(1), m.group(2)
    if table not in cols:
        continue  # CTE эсвэл dual
    if alias in KEYWORDS:
        alias = None
    # alias-гүй бол тухайн CTE/subquery-ийн төгсгөл («\n)») хүртэлх хэсгийг харна
    rest = code[m.end():]
    scope = code if alias else rest[:rest.find("\n)") if "\n)" in rest else len(rest)]
    missing = []
    for options in CHECKS:
        have = [c for c in options if c in cols[table]]
        if not have:
            continue
        pat = r"\b" + (re.escape(alias) + r"\." if alias else "") + r"(" + "|".join(have) + r")\b"
        if not re.search(pat, scope):
            missing.append(have[0])
    line = code[:m.start()].count("\n") + 1
    if missing:
        bad += 1
        print(f"⚠️  {line}-р мөр: {table}{' ' + alias if alias else ''} — нөхцөл алга: {', '.join(missing)}")
    else:
        print(f"✓  {line}-р мөр: {table}{' ' + alias if alias else ''}")
sys.exit(1 if bad else 0)
