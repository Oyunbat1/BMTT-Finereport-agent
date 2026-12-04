"""Ерөнхий .cpt үүсгэгч (build_tmb5.py-ийн логикийг mapping.json-оор удирддаг болгосон).
Суурь: samples/-ийн .cpt (XML бүтэц, style). Тайлан бүрийн ялгаа (merge, багана, бүлэглэл, хэмжээ) mapping.json-д.
Ажиллуулах: python3 scripts/build_cpt.py output/<name>/mapping.json samples/<sample>.cpt output/<name>/<name>.cpt [--sql файл]
  --sql: mapping.json-ийн dataset.sql_file-ийг дарж бичнэ (regression-д хуучин SQL өгөхөд).
Бүтэц: «Бүгд» мөр → бүлэг бүрт (нэрийн мөр = дэд нийлбэр, group_field мөр = дэд нийлбэр, detail мөр) → kind-аар нийлбэр.
detail.flat = true: байгууллага нь хамгийн доод түвшин (ТМБ-6) → бүлэг бүрт нэрийн мөр (дэд нийлбэр) + байгууллагын мөр.
layout.repeat_label_cols: «үргэлжлэл» хэсгүүдэд бүлгийн нэрийг давтах баганууд (ТМБ-6: AW, CL).
detail.fixed = true: Excel-ийн мөр бүр тогтмол (ТМБ-6.1: 77 үзүүлэлт). Утга = dataset-ийн key (ROW_NO) = МД мөр; бүлэглэлгүй.
"""
import html, json, re, sys, uuid, zipfile
from pathlib import Path
from openpyxl import load_workbook
from openpyxl.utils import column_index_from_string as ci, get_column_letter as L

ROOT = Path(__file__).resolve().parent.parent
args = sys.argv[1:]
SQL_OVERRIDE = None
if "--sql" in args:
    i = args.index("--sql"); SQL_OVERRIDE = Path(args[i + 1]); del args[i:i + 2]
if len(args) != 3: sys.exit(__doc__)
MAP, SAMPLE, OUT = (Path(a) for a in args)
M = json.loads(MAP.read_text(encoding="utf-8"))

XL = M["excel"]
XLSX = next(ROOT.glob(XL["file"])) if any(ch in XL["file"] for ch in "*?") else ROOT / XL["file"]
SHEET = XL["sheet"]
LAY = M["layout"]
OFF = LAY["col_offset"]
NCOL = ci(XL["last_col"])
DATA_COLS = M["columns"]
NUM = M["numeric_columns"]
TXT = set(M["text_columns"])
DET = M["detail"]
GCOL = DET.get("group_col", "A")
ALLC = [L(i) for i in range(1, NCOL + 1)]
BLANK = [c for c in ALLC if c != GCOL and c not in NUM]                 # нийлбэрийн мөрөнд хоосон
CHAIN = list(DET.get("parents", {}))                                            # detail-ийн эцэг-хүүхдийн гинж
REST = [c for c in ALLC if c in DATA_COLS and c not in CHAIN and c not in NUM]
EMPTY_D = [c for c in ALLC if c != GCOL and c not in DATA_COLS]         # detail мөрөнд өгөгдөлгүй
VARS = M.get("condition_vars", {})
GROUPS = [(g["name"], re.sub(r"\{(\w+)\}", lambda m: VARS[m.group(1)], g["condition"]), g["kind"]) for g in M.get("groups", [])]

def fc(col_letter): return ci(col_letter) - 1 + OFF        # Excel үсэг -> FR 0-based багана
def ref(col_letter, r0): return f"{L(fc(col_letter)+1)}{r0+1}"  # FR формулд 1-based
def split_ref(a): c, r = re.match(r"([A-Z]+)(\d+)", a).groups(); return c, int(r)

# --- Style-ууд (sample-ийн StyleList-ийн төгсгөлд нэмэгдэнэ). FR: horizontal 0=төв 2=зүүн, vertical 1=дээр; font size = pt*8
ST = M["styles"]
def _st(h=0, v=None, bold=False, size=ST["size"], fill=None, border=True):
    a = f' horizontal_alignment="{h}"' + (f' vertical_alignment="{v}"' if v is not None else "")
    bg = (f'<Background name="ColorBackground">\n<color>\n<FineColor color="{fill}" hor="-1" ver="-1"/>\n</color>\n</Background>' if fill else '<Background name="NullBackground"/>')
    bd = '<Border>\n<Top style="1"/>\n<Bottom style="1"/>\n<Left style="1"/>\n<Right style="1"/>\n</Border>' if border else '<Border/>'
    return f'<Style{a} imageLayout="1">\n<FRFont name="{ST["font"]}" style="{1 if bold else 0}" size="{size*8}"/>\n{bg}\n{bd}\n</Style>'
COL = ST["colors"]
NEW_STYLES = {
 "title": _st(h=0, bold=True, size=ST["title_size"], border=False),
 "hdr":   _st(h=0),
 "txt":   _st(h=2),
 "num":   _st(h=0),
 "all_l": _st(h=2, bold=True, fill=COL["all"]),   "all_n": _st(h=0, bold=True, fill=COL["all"]),
 "grp_l": _st(h=2, bold=True, fill=COL["group"]), "grp_n": _st(h=0, bold=True, fill=COL["group"]),
 "org_l": _st(h=2, v=1, bold=True, fill=COL["org"]), "org_n": _st(h=0, bold=True, fill=COL["org"]),
}
sample = SAMPLE.read_text(encoding="utf-8")
_base = len(re.findall(r"<Style[ >]", re.search(r"<StyleList>.*?</StyleList>", sample, re.S).group(0)))
S = {k: _base + i for i, k in enumerate(NEW_STYLES)}

cells = []
def text(c, r, t, s=4, cs=1, rs=1):
    span = (f' cs="{cs}"' if cs > 1 else "") + (f' rs="{rs}"' if rs > 1 else "")
    cells.append(f'<C c="{c}" r="{r}"{span} s="{s}">\n<O>\n<![CDATA[{t}]]></O>\n<PrivilegeControl/>\n<Expand/>\n</C>')
def empty(c, r, s=1):
    cells.append(f'<C c="{c}" r="{r}" s="{s}">\n<PrivilegeControl/>\n<Expand/>\n</C>')
def formula(c, r, f, s=1):
    cells.append(f'<C c="{c}" r="{r}" s="{s}">\n<O t="XMLable" class="com.fr.base.Formula">\n<Attributes>\n<![CDATA[={f}]]></Attributes>\n</O>\n<PrivilegeControl/>\n<Expand/>\n</C>')
def dscol(c, r, col, left=None, cond=None, s=1, rs=1, cs=1):
    cnd = (f'<Condition class="com.fr.data.condition.FormulaCondition">\n<Formula>\n<![CDATA[{cond}]]></Formula>\n</Condition>\n' if cond else "")
    par = f' leftParentDefault="false" left="{left}"' if left else ' leftParentDefault="false" upParentDefault="false"'
    span = (f' cs="{cs}"' if cs > 1 else "") + (f' rs="{rs}"' if rs > 1 else "")
    cells.append(f'<C c="{c}" r="{r}"{span} s="{s}">\n<O t="DSColumn">\n<Attributes dsName="{DSN}" columnName="{col}"/>\n{cnd}<Complex/>\n'
                 f'<RG class="com.fr.report.cell.cellattr.core.group.FunctionGrouper"/>\n<Parameters/>\n<cellSortAttr/>\n</O>\n'
                 f'<PrivilegeControl/>\n<Expand dir="0"{par}>\n<cellSortAttr/>\n</Expand>\n</C>')
DSN = M["dataset"]["name"]

# --- Merge: mapping-д жагсаалт, layout.json-ийн зам, эсвэл "xlsx" (sheet XML-ийн <mergeCell>)
def xlsx_merges():
    z = zipfile.ZipFile(XLSX)
    wb, rels = z.read("xl/workbook.xml").decode(), z.read("xl/_rels/workbook.xml.rels").decode()
    rid = next(re.search(r'r:id="([^"]+)"', t).group(1) for t in re.findall(r"<sheet [^>]*>", wb)
               if html.unescape(re.search(r'name="([^"]+)"', t).group(1)) == SHEET)
    tgt = next(re.search(r'Target="([^"]+)"', t).group(1) for t in re.findall(r"<Relationship [^>]*>", rels) if f'Id="{rid}"' in t)
    return re.findall(r'<mergeCell ref="([^"]+)"', z.read("xl/" + tgt.lstrip("/").removeprefix("xl/")).decode())
H = LAY["header"]
src = LAY["merges"]
if isinstance(src, list): MERGES = src
elif src == "xlsx": MERGES = xlsx_merges()
else: MERGES = next(s for s in json.loads((ROOT / src).read_text(encoding="utf-8"))["sheets"] if s["name"] == SHEET)["merged"]
MERGES = [m for m in MERGES if ":" in m and H["excel_from"] <= split_ref(m.split(":")[0])[1] <= H["excel_to"]]

# --- Гарчиг ба толгой Excel-ээс
ws = load_workbook(XLSX, read_only=True)[SHEET]
grid = {}
max_r = max([H["excel_to"]] + [split_ref(t["excel"])[1] for t in LAY["title_cells"]])
for r_idx, row in enumerate(ws.iter_rows(min_row=1, max_row=max_r, max_col=NCOL, values_only=True), 1):
    for c_idx, v in enumerate(row, 1):
        if v not in (None, ""): grid[(r_idx, c_idx)] = " ".join(str(v).split())
for t in LAY["title_cells"]:
    c, r = split_ref(t["excel"])
    text(fc(c), t["row"], grid.get((r, ci(c)), ""), s=S["title"], cs=NCOL)
merged = {}
for m in MERGES:
    (ca, ra), (cb, rb) = (split_ref(x) for x in m.split(":"))
    merged[(ra, ci(ca))] = (ci(cb) - ci(ca) + 1, rb - ra + 1)
covered = set()
for (r, c), (cs, rs) in merged.items():
    for rr in range(r, r + rs):
        for cc in range(c, c + cs):
            if (rr, cc) != (r, c): covered.add((rr, cc))
shift = H["excel_from"] - H["row"]
for xr in range(H["excel_from"], H["excel_to"] + 1):
    for xc in range(1, NCOL + 1):
        if (xr, xc) in covered: continue
        cs, rs = merged.get((xr, xc), (1, 1))
        t = grid.get((xr, xc), "")
        if t: text(xc - 1 + OFF, xr - shift, t, s=S["hdr"], cs=cs, rs=rs)
        else: empty(xc - 1 + OFF, xr - shift, s=S["hdr"])

# --- Өгөгдлийн хэсэг
def sty(c): return S["txt"] if c in TXT else S["num"]
REP = LAY.get("repeat_label_cols", [])
BLANK_L = [c for c in BLANK if c not in REP]
def label(rr, name, sl, sn):   # бүлэг / нийлбэрийн мөрийн нэр (REP баганад давтана)
    for c in [GCOL] + REP: text(fc(c), rr, name, s=sl)
    for c in BLANK_L: empty(fc(c), rr, s=sn)
R_ALL = LAY["data_row"]
label_rows = []
r = R_ALL + 1
if DET.get("fixed"):                       # тогтмол мөр: Excel-ийн мөр бүр → FR мөр, утга = key = МД
    KEY, LBL, ROWS_D = DET["key"], DET["label_cols"], set(DET["data_rows"])
    xf, xt = DET["excel_from"], DET["excel_to"]
    for xr, row in enumerate(ws.iter_rows(min_row=xf, max_row=xt, max_col=NCOL, values_only=True), xf):
        fr = R_ALL + xr - xf
        md = row[ci(DET["md_col"]) - 1]
        for c in ALLC:
            v = row[ci(c) - 1]
            if c in LBL: text(fc(c), fr, "" if v is None else " ".join(str(v).split()), s=sty(c))
            elif c in DATA_COLS and md in ROWS_D: dscol(fc(c), fr, DATA_COLS[c], cond=f"{KEY} = {md}", s=S["num"])
            else: empty(fc(c), fr, s=S["num"])
    bt = DET.get("block_title")
    if bt: dscol(OFF, bt["row"], bt["field"], cond=f"{KEY} = {min(ROWS_D)}", s=S["title"], cs=NCOL)
    last_row = R_ALL + xt - xf
for name, cond, kind in ([] if DET.get("fixed") else GROUPS):
    if DET.get("flat"):
        rl, ro = r, r + 1
        label_rows.append((rl, kind))
        label(rl, name, S["grp_l"], S["grp_n"])
        for c in NUM: formula(fc(c), rl, f"sum({ref(c, ro)})", s=S["grp_n"])
        dscol(fc(GCOL), ro, DET["group_field"], cond=cond, s=S["txt"])
        for c in [c for c in ALLC if c != GCOL]:
            if c in DATA_COLS: dscol(fc(c), ro, DATA_COLS[c], left=ref(GCOL, ro), s=sty(c))
            else: empty(fc(c), ro, s=S["num"])
        r += 2
        continue
    rl, rsb, rd = r, r + 1, r + 2
    label_rows.append((rl, kind))
    label(rl, name, S["grp_l"], S["grp_n"])
    for c in NUM: formula(fc(c), rl, f"sum({ref(c, rsb)})", s=S["grp_n"])
    dscol(fc(GCOL), rsb, DET["group_field"], cond=cond, s=S["org_l"], rs=2)   # group_field: дэд нийлбэр + detail
    for c in BLANK: empty(fc(c), rsb, s=S["org_n"])
    for c in NUM: formula(fc(c), rsb, f"sum({ref(c, rd)})", s=S["org_n"])
    for c in CHAIN: dscol(fc(c), rd, DATA_COLS[c], left=ref(DET["parents"][c], rd if DET["parents"][c] != GCOL else rsb), s=sty(c))
    for c in REST + NUM: dscol(fc(c), rd, DATA_COLS[c], left=ref(DET["default_parent"], rd), s=sty(c))
    for c in EMPTY_D: empty(fc(c), rd, s=S["num"])
    r += 3
if not DET.get("fixed"):
    TOT = M["totals"]
    label(R_ALL, TOT["label"], S["all_l"], S["all_n"])
    for c in NUM: formula(fc(c), R_ALL, "sum(" + ",".join(ref(c, x) for x, _ in label_rows) + ")", s=S["all_n"])
    for off, k in enumerate(TOT["by_kind"]):
        rr = r + off
        label(rr, k["name"], S["all_l"], S["all_n"])
        for c in NUM: formula(fc(c), rr, "sum(" + ",".join(ref(c, x) for x, kk in label_rows if kk == k["kind"]) + ")", s=S["all_n"])
    last_row = r + len(TOT["by_kind"]) - 1

# --- Sample-ийн XML бүтэц дээр угсрах
s = sample
D = M["dataset"]
SQL = (SQL_OVERRIDE or ROOT / D["sql_file"]).read_text(encoding="utf-8").strip()
PARAMS = sorted(set(re.findall(r"\$\{(\w+)\}", SQL)))
ds_xml = (f'<TableDataMap>\n<TableData name="{DSN}" class="com.fr.data.impl.DBTableData">\n<Desensitizations desensitizeOpen="false"/>\n<Parameters>\n'
          + "".join(f'<Parameter>\n<Attributes name="{n}"/>\n<O>\n<![CDATA[]]></O>\n</Parameter>\n' for n in PARAMS)
          + '</Parameters>\n<Attributes maxMemRowCount="-1"/>\n<Connection class="com.fr.data.impl.NameDatabaseConnection">\n<DatabaseName>\n'
          + f'<![CDATA[{D["connection"]}]]></DatabaseName>\n</Connection>\n'
          + f'<Query>\n<![CDATA[{SQL}]]></Query>\n<PageQuery>\n<![CDATA[]]></PageQuery>\n</TableData>\n</TableDataMap>')
s = re.sub(r"<TableDataMap>.*?</TableDataMap>", lambda m: ds_xml, s, flags=re.S)   # sample-ийн dataset (RowData) бүхэлдээ солигдоно
for nm in re.findall(r'<Report class="com.fr.report.worksheet.WorkSheet" name="([^"]+)">', s)[1:]:   # эхний sheet л үлдэнэ
    s = re.sub(rf'<Report class="com.fr.report.worksheet.WorkSheet" name="{re.escape(nm)}">.*?</Report>\n', "", s, flags=re.S)
s = re.sub(r"<StrategyConfigsAttr .*?</StrategyConfigsAttr>\n", "", s, flags=re.S)
Z = M["sizes"]
PX = 38100  # FR нэгж = px * 38100 (sample: 2743200 = 72px)
widths = [Z["offset_col_px"]*PX]*OFF + [int((Z["col_widths"].get(L(i), Z["col_width_default"])*7 + 5) * PX) for i in range(1, NCOL+1)]
pt = lambda v: int(v * 4/3 * PX)
heights = [pt(v) for v in Z["head_row_heights_pt"]] + [pt(Z["row_height_pt"])]*(last_row + 1 - len(Z["head_row_heights_pt"]))
s = re.sub(r'(<RowHeight defaultValue="\d+">\s*<!\[CDATA\[).*?(\]\]>)', lambda m: m.group(1) + ",".join(map(str, heights)) + m.group(2), s, count=1, flags=re.S)
s = re.sub(r'(<ColumnWidth defaultValue="\d+">\s*<!\[CDATA\[).*?(\]\]>)', lambda m: m.group(1) + ",".join(map(str, widths)) + m.group(2), s, count=1, flags=re.S)
s = s.replace("</StyleList>", "\n".join(NEW_STYLES.values()) + "\n</StyleList>", 1)
s = re.sub(r"<CellElementList>.*?</CellElementList>", lambda m: "<CellElementList>\n" + "\n".join(cells) + "\n</CellElementList>", s, count=1, flags=re.S)
nid = str(uuid.uuid4())
s = re.sub(r'forkId="[^"]+"', f'forkId="{nid}"', s); s = re.sub(r'TemplateId="[^"]+"', f'TemplateId="{nid}"', s)
assert "<RowData" not in s and "EmbeddedTableData" not in s and "]]>" not in SQL, "sample-ийн өгөгдөл үлдсэн байна"
bad = set(re.findall(r'columnName="([^"]+)"', s)) - set(re.findall(r"\b[A-Z_][A-Z0-9_]*\b", SQL.upper()))
assert not bad, f"dataset-ийн SQL-д байхгүй багана: {sorted(bad)}"
OUT.parent.mkdir(parents=True, exist_ok=True)
OUT.write_text(s, encoding="utf-8")
print(OUT, len(cells), "cells, rows", last_row + 1)
