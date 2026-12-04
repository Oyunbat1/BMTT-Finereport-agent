"""ТМБ-5 (тусгай зөвшөөрөл) .cpt үүсгэгч.
Суурь: samples/tvets_org_sum_permission.2026.cpt (XML бүтэц, style). Dataset-ийг XML-д оруулахгүй:
нүднүүд ds1-д холбогдоно, SQL нь output/tmb5/dataset.sql. Хэрэглэгч Designer-т ds1 үүсгэнэ.
Ажиллуулах: python3 scripts/build_tmb5.py
"""
import re, uuid
from pathlib import Path
from openpyxl import load_workbook
from openpyxl.utils import column_index_from_string as ci, get_column_letter as L

ROOT = Path(__file__).resolve().parent.parent
SAMPLE = ROOT / "samples" / "tvets_org_sum_permission.2026.cpt"
XLSX = next((ROOT / "input").glob("*.xlsx"))
SHEET = "З-ТМБ-5 тусгай зөвшөөрөл"
OUT = ROOT / "output" / "tmb5" / "tmb5_license_2026.cpt"
OFF = 3            # sample-ийн адил эхний 3 нарийн багана
NCOL = ci("AP")    # Excel A..AP = 42 багана

# Excel толгойн merge (rows 12-15) — xlsx-ээс гаргасан
MERGES = """A12:A15 B12:B15 C12:C15 D12:D15 E12:E15 F12:F15 G12:M12 N12:T12 U12:AA12 AB12:AH12 AI12:AL12 AM12:AM15 AN12:AP12
G13:G15 H13:J13 K13:M13 N13:N15 O13:Q13 R13:T13 U13:U15 V13:X13 Y13:AA13 AB13:AB15 AC13:AE13 AF13:AH13 AI13:AI15 AJ13:AJ15 AK13:AK15 AL13:AL15 AN13:AN15 AO13:AO15 AP13:AP15
H14:H15 I14:I15 J14:J15 K14:K15 L14:L15 M14:M15 O14:O15 P14:P15 Q14:Q15 R14:R15 S14:S15 T14:T15 V14:V15 W14:W15 X14:X15 Y14:Y15 Z14:Z15 AA14:AA15 AC14:AC15 AD14:AD15 AE14:AE15 AF14:AF15 AG14:AG15 AH14:AH15""".split()

# Excel багана -> dataset багана (өгөгдлийн мөр)
DATA_COLS = {
 "B":"BROAD_FIELD_NAME","C":"INDEX_CODE","D":"INDEX_NAME","E":"QUAL_LEVEL",
 "G":"PREV_ALL","H":"PREV_TECH","I":"PREV_TECH_15","J":"PREV_TECH_3","K":"PREV_PROF","L":"PREV_PROF_1","M":"PREV_PROF_3",
 "N":"NEW_ALL","O":"NEW_TECH","P":"NEW_TECH_15","Q":"NEW_TECH_3","R":"NEW_PROF","S":"NEW_PROF_1","T":"NEW_PROF_3",
 "U":"REM_ALL","V":"REM_TECH","W":"REM_TECH_15","X":"REM_TECH_3","Y":"REM_PROF","Z":"REM_PROF_1","AA":"REM_PROF_3",
 "AB":"TOT_ALL","AC":"TOT_TECH","AD":"TOT_TECH_15","AE":"TOT_TECH_3","AF":"TOT_PROF","AG":"TOT_PROF_1","AH":"TOT_PROF_3",
 "AI":"SHIFT_DAY","AJ":"SHIFT_NIGHT","AK":"SHIFT_HOSMOG","AL":"SHIFT_EMPLOYMENT","AM":"EXPIRED_DATE",
 "AN":"ACCR_ALL","AO":"ACCR_INTL","AP":"ACCR_DOM"}
NUM = [c for c in DATA_COLS if ci(c) >= ci("G") and c != "AM"]

GOV = "(GOVERNMENT_PROPERTY_FULL = 1 || GOVERNMENT_INCLUDED = 1 || GOVERNMENT_PROPERTY_COOPERATED = 1 || PROVINCE_PROPERTY_FULL = 1 || PROVINCE_INCLUDED = 1 || PROVINCE_PROPERTY_COOPERATED = 1)"
PRV = "(MN_PERSONAL_PRORPERTY = 1 || FOREIGN_COOPERATED_PERSONAL = 1 || FOREIGN_PERSONAL_PROPERTY = 1)"
GROUPS = [  # sample-ийн яг ижил шүүлтүүд
 ("Төрийн өмчийн МБС", f"IS_VOCATIONAL = 1 && {GOV}", "GOV"),
 ("Хувийн өмчийн МБС", f"IS_VOCATIONAL = 1 && {PRV}", "PRV"),
 ("Төрийн өмчийн ПК", f"IS_PK = 1 && {GOV}", "GOV"),
 ("Хувийн өмчийн ПК", f"IS_PK = 1 && {PRV}", "PRV"),
 ("Төрийн өмчийн бусад хэв шинж бүхий сургалтын байгууллага", f"(IS_PROFESIONAL_ORG = 1 || IS_OTHER_ORG = 1) && {GOV}", "GOV"),
]

def fc(col_letter): return ci(col_letter) - 1 + OFF        # Excel үсэг -> FR 0-based багана
def ref(col_letter, r0): return f"{L(fc(col_letter)+1)}{r0+1}"  # FR формулд 1-based

# --- Шинэ style-ууд (sample-ийн StyleList-ийн төгсгөлд нэмэгдэнэ). FR: horizontal 0=төв 2=зүүн, vertical 1=дээр; font size = pt*8
def _st(h=0, v=None, bold=False, size=9, fill=None, border=True):
    a = f' horizontal_alignment="{h}"' + (f' vertical_alignment="{v}"' if v is not None else "")
    bg = (f'<Background name="ColorBackground">\n<color>\n<FineColor color="{fill}" hor="-1" ver="-1"/>\n</color>\n</Background>' if fill else '<Background name="NullBackground"/>')
    bd = '<Border>\n<Top style="1"/>\n<Bottom style="1"/>\n<Left style="1"/>\n<Right style="1"/>\n</Border>' if border else '<Border/>'
    return f'<Style{a} imageLayout="1">\n<FRFont name="Arial" style="{1 if bold else 0}" size="{size*8}"/>\n{bg}\n{bd}\n</Style>'
YELLOW, BLUE, PEACH = -3380, -2233353, -203562
NEW_STYLES = {
 "title": _st(h=0, bold=True, size=12, border=False),
 "hdr":   _st(h=0),
 "txt":   _st(h=2),
 "num":   _st(h=0),
 "all_l": _st(h=2, bold=True, fill=YELLOW), "all_n": _st(h=0, bold=True, fill=YELLOW),
 "grp_l": _st(h=2, bold=True, fill=BLUE),   "grp_n": _st(h=0, bold=True, fill=BLUE),
 "org_l": _st(h=2, v=1, bold=True, fill=PEACH), "org_n": _st(h=0, bold=True, fill=PEACH),
}
_base = len(re.findall(r"<Style[ >]", re.search(r"<StyleList>.*?</StyleList>", SAMPLE.read_text(encoding="utf-8"), re.S).group(0)))
S = {k: _base + i for i, k in enumerate(NEW_STYLES)}

cells = []
def text(c, r, t, s=4, cs=1, rs=1):
    span = (f' cs="{cs}"' if cs > 1 else "") + (f' rs="{rs}"' if rs > 1 else "")
    cells.append(f'<C c="{c}" r="{r}"{span} s="{s}">\n<O>\n<![CDATA[{t}]]></O>\n<PrivilegeControl/>\n<Expand/>\n</C>')
def empty(c, r, s=1):
    cells.append(f'<C c="{c}" r="{r}" s="{s}">\n<PrivilegeControl/>\n<Expand/>\n</C>')
def formula(c, r, f, s=1):
    cells.append(f'<C c="{c}" r="{r}" s="{s}">\n<O t="XMLable" class="com.fr.base.Formula">\n<Attributes>\n<![CDATA[={f}]]></Attributes>\n</O>\n<PrivilegeControl/>\n<Expand/>\n</C>')
def dscol(c, r, col, left=None, cond=None, s=1, rs=1):
    cnd = (f'<Condition class="com.fr.data.condition.FormulaCondition">\n<Formula>\n<![CDATA[{cond}]]></Formula>\n</Condition>\n' if cond else "")
    par = f' leftParentDefault="false" left="{left}"' if left else ' leftParentDefault="false" upParentDefault="false"'
    span = f' rs="{rs}"' if rs > 1 else ""
    cells.append(f'<C c="{c}" r="{r}"{span} s="{s}">\n<O t="DSColumn">\n<Attributes dsName="ds1" columnName="{col}"/>\n{cnd}<Complex/>\n'
                 f'<RG class="com.fr.report.cell.cellattr.core.group.FunctionGrouper"/>\n<Parameters/>\n<cellSortAttr/>\n</O>\n'
                 f'<PrivilegeControl/>\n<Expand dir="0"{par}>\n<cellSortAttr/>\n</Expand>\n</C>')

# --- Гарчиг ба толгой Excel-ээс
ws = load_workbook(XLSX, read_only=True)[SHEET]
grid = {}
for r_idx, row in enumerate(ws.iter_rows(min_row=1, max_row=16, max_col=NCOL, values_only=True), 1):
    for c_idx, v in enumerate(row, 1):
        if v not in (None, ""): grid[(r_idx, c_idx)] = " ".join(str(v).split())
text(OFF, 2, grid.get((5, 1), ""), s=S["title"], cs=NCOL)
text(OFF, 3, grid.get((6, 1), ""), s=S["title"], cs=NCOL)
merged = {}
for m in MERGES:
    a, b = m.split(":")
    ca, ra = re.match(r"([A-Z]+)(\d+)", a).groups(); cb, rb = re.match(r"([A-Z]+)(\d+)", b).groups()
    merged[(int(ra), ci(ca))] = (ci(cb) - ci(ca) + 1, int(rb) - int(ra) + 1)
covered = set()
for (r, c), (cs, rs) in merged.items():
    for rr in range(r, r + rs):
        for cc in range(c, c + cs):
            if (rr, cc) != (r, c): covered.add((rr, cc))
for xr in range(12, 17):          # Excel 12..16 -> FR 5..9
    for xc in range(1, NCOL + 1):
        if (xr, xc) in covered: continue
        cs, rs = merged.get((xr, xc), (1, 1))
        t = grid.get((xr, xc), "")
        if t: text(xc - 1 + OFF, xr - 7, t, s=S["hdr"], cs=cs, rs=rs)
        else: empty(xc - 1 + OFF, xr - 7, s=S["hdr"])

# --- Өгөгдлийн хэсэг
R_ALL = 10
label_rows = []
r = R_ALL + 1
for name, cond, kind in GROUPS:
    rl, rsb, rd = r, r + 1, r + 2
    label_rows.append((rl, kind))
    text(fc("A"), rl, name, s=S["grp_l"])
    for c in ["B","C","D","E","F","AM"]: empty(fc(c), rl, s=S["grp_n"])
    for c in NUM: formula(fc(c), rl, f"sum({ref(c, rsb)})", s=S["grp_n"])
    a_ref = ref("A", rsb)
    dscol(fc("A"), rsb, "LEGAL_NAME", cond=cond, s=S["org_l"], rs=2)          # байгууллага: дэд нийлбэр + мэргэжлүүд
    for c in ["B","C","D","E","F","AM"]: empty(fc(c), rsb, s=S["org_n"])
    for c in NUM: formula(fc(c), rsb, f"sum({ref(c, rd)})", s=S["org_n"])
    dscol(fc("B"), rd, "BROAD_FIELD_NAME", left=a_ref, s=S["txt"])
    dscol(fc("C"), rd, "INDEX_CODE", left=ref("B", rd), s=S["num"])
    dscol(fc("D"), rd, "INDEX_NAME", left=ref("C", rd), s=S["txt"])
    for c in ["E","AM"] + NUM: dscol(fc(c), rd, DATA_COLS[c], left=ref("C", rd), s=S["num"])
    empty(fc("F"), rd, s=S["num"])
    r += 3
text(fc("A"), R_ALL, "Бүгд мөр1=(2+...)", s=S["all_l"])
for c in ["B","C","D","E","F","AM"]: empty(fc(c), R_ALL, s=S["all_n"])
for c in NUM: formula(fc(c), R_ALL, "sum(" + ",".join(ref(c, x) for x, _ in label_rows) + ")", s=S["all_n"])
for off, (nm, kind) in enumerate([("Төрийн", "GOV"), ("Хувийн", "PRV")]):
    rr = r + off
    text(fc("A"), rr, nm, s=S["all_l"])
    for c in ["B","C","D","E","F","AM"]: empty(fc(c), rr, s=S["all_n"])
    for c in NUM: formula(fc(c), rr, "sum(" + ",".join(ref(c, x) for x, k in label_rows if k == kind) + ")", s=S["all_n"])
last_row = r + 1

# --- Sample-ийн XML бүтэц дээр угсрах
s = SAMPLE.read_text(encoding="utf-8")
SQL = (ROOT / "output" / "tmb5" / "dataset_paste.sql").read_text(encoding="utf-8").strip()
PARAMS = sorted(set(re.findall(r"\$\{(\w+)\}", SQL)))
ds_xml = ('<TableDataMap>\n<TableData name="ds1" class="com.fr.data.impl.DBTableData">\n<Desensitizations desensitizeOpen="false"/>\n<Parameters>\n'
          + "".join(f'<Parameter>\n<Attributes name="{n}"/>\n<O>\n<![CDATA[]]></O>\n</Parameter>\n' for n in PARAMS)
          + '</Parameters>\n<Attributes maxMemRowCount="-1"/>\n<Connection class="com.fr.data.impl.NameDatabaseConnection">\n<DatabaseName>\n<![CDATA[TVET_REAL]]></DatabaseName>\n</Connection>\n'
          + f'<Query>\n<![CDATA[{SQL}]]></Query>\n<PageQuery>\n<![CDATA[]]></PageQuery>\n</TableData>\n</TableDataMap>')
s = re.sub(r"<TableDataMap>.*?</TableDataMap>", lambda m: ds_xml, s, flags=re.S)
s = re.sub(r'<Report class="com.fr.report.worksheet.WorkSheet" name="sheet2">.*?</Report>\n', "", s, flags=re.S)
s = re.sub(r"<StrategyConfigsAttr .*?</StrategyConfigsAttr>\n", "", s, flags=re.S)
XL_W = {"A":19.85,"B":34.17,"C":13.5,"D":31.5,"E":14.35,"F":7.5,"G":6,"K":5.5,"L":6,"M":5.85,"N":5.85,"Q":6,"R":7,"S":6.67,"AM":20.17,"AN":7.67,"AO":7.67,"AP":7.67}
for c in ["AB","AC","AD","AE","AF","AG","AH"]: XL_W[c] = 6.5
PX = 38100  # FR нэгж = px * 38100 (sample: 2743200 = 72px)
widths = [5*PX]*OFF + [int((XL_W.get(L(i), 4.67)*7 + 5) * PX) for i in range(1, NCOL+1)]
pt = lambda v: int(v * 4/3 * PX)
heights = [pt(14.6)]*2 + [pt(20.25)]*2 + [pt(8)] + [pt(38.6), pt(26.6), pt(14.6), pt(44.25), pt(14.6)] + [pt(14.6)]*(last_row - 9)
s = re.sub(r'(<RowHeight defaultValue="\d+">\s*<!\[CDATA\[).*?(\]\]>)', lambda m: m.group(1) + ",".join(map(str, heights)) + m.group(2), s, count=1, flags=re.S)
s = re.sub(r'(<ColumnWidth defaultValue="\d+">\s*<!\[CDATA\[).*?(\]\]>)', lambda m: m.group(1) + ",".join(map(str, widths)) + m.group(2), s, count=1, flags=re.S)
s = s.replace("</StyleList>", "\n".join(NEW_STYLES.values()) + "\n</StyleList>", 1)
s = re.sub(r"<CellElementList>.*?</CellElementList>", lambda m: "<CellElementList>\n" + "\n".join(cells) + "\n</CellElementList>", s, count=1, flags=re.S)
nid = str(uuid.uuid4())
s = re.sub(r'forkId="[^"]+"', f'forkId="{nid}"', s); s = re.sub(r'TemplateId="[^"]+"', f'TemplateId="{nid}"', s)
assert "<RowData" not in s and "EmbeddedTableData" not in s and "]]>" not in SQL, "sample-ийн өгөгдөл үлдсэн байна"
OUT.write_text(s, encoding="utf-8")
print(OUT, len(cells), "cells, rows", last_row + 1)
