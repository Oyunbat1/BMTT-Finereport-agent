"""Pipeline-ийн алхмууд — scripts/-ийн одоогийн скриптүүдийг дуудна (шинэ логик зохиохгүй).
Төсөл бүр DATA/<slug>/ хавтаст: input.xlsx, meta.json, layout.json, mapping.md, mapping.json, views.sql, dataset.sql, history/.
"""
import json, os, re, shutil, subprocess, sys, zipfile
from concurrent.futures import ProcessPoolExecutor, as_completed
from datetime import datetime
from pathlib import Path

from openpyxl import load_workbook

ROOT = Path(__file__).resolve().parent.parent          # finereport-agent/
SCRIPTS = ROOT / "scripts"
DATA = Path(__import__("os").environ.get("FR_DATA", ROOT / "webapp" / "data" / "projects"))
EDITABLE = ["mapping.md", "mapping.json", "views.sql", "dataset.sql"]
# Өгөгдөлгүй sample (scripts/strip_sample.py). Байхгүй бол repo-ийн samples/
SAMPLES = ROOT / "webapp" / "samples" if (ROOT / "webapp" / "samples").exists() else ROOT / "samples"


def now():
    return datetime.now().strftime("%Y-%m-%d %H:%M")


def slugify(name):
    s = re.sub(r"[^\w]+", "-", name.lower()).strip("-_")  # кирилл үсгийг хадгална (ТМБ-5 → тмб-5)
    return s or "report-" + datetime.now().strftime("%Y%m%d%H%M%S")


# ---------- төсөл ----------
def pdir(slug):
    d = (DATA / slug).resolve()
    if DATA.resolve() not in d.parents:
        raise ValueError("буруу төсөл")
    return d


def meta(slug):
    return json.loads((pdir(slug) / "meta.json").read_text(encoding="utf-8"))


def save_meta(slug, m):
    (pdir(slug) / "meta.json").write_text(json.dumps(m, ensure_ascii=False, indent=2), encoding="utf-8")


def projects():
    DATA.mkdir(parents=True, exist_ok=True)
    out = [meta(p.name) | {"slug": p.name} for p in DATA.iterdir() if (p / "meta.json").exists()]
    # шинэ нь эхэнд; нэг багцын тайлангууд Excel-ийн sheet-ийн дарааллаар
    return sorted(out, key=lambda m: (m.get("created", ""), -m.get("index", 0)), reverse=True)


def create(name, xlsx_bytes, user, batch=None, index=0, created=None):
    slug = slugify(name)
    while (DATA / slug).exists():
        slug += "-2"
    d = DATA / slug
    (d / "history").mkdir(parents=True)
    (d / "input.xlsx").write_bytes(xlsx_bytes)
    save_meta(slug, {"name": name, "created": created or now(), "created_by": user, "sheet": None, "batch": batch, "index": index,
                     "approved": None, "log": [f"{now()} {user}: үүсгэсэн" + (f" («{batch}» багцаас)" if batch else "")]})
    return slug


# ---------- 0. Олон sheet-тэй upload → sheet бүр тусдаа төсөл ----------
UPLOADS = DATA.parent / "uploads"
SKIP_SHEETS = {"Export Summary"}  # Numbers-ийн export-ын хураангуй хуудас


def numbers_to_xlsx(src, dst):
    """.numbers → .xlsx Numbers app-аар (формат, merge бүрэн хадгалагдана). Зөвхөн macOS дээр."""
    if sys.platform != "darwin":
        raise ValueError(".numbers файлыг Numbers-аар .xlsx болгож экспорт хийгээд оруулна уу (сервер macOS биш)")
    q = lambda p: json.dumps(str(p), ensure_ascii=False)  # AppleScript-ийн тэмдэгт мөр
    # 46MB файлын экспорт 2 минутаас удаан — AppleEvent-ийн анхдагч 120 сек хангалтгүй
    run(["osascript", "-e", f'with timeout of 900 seconds\ntell application "Numbers"\nset d to open POSIX file {q(src)}\n'
                            f'export d to POSIX file {q(dst)} as Microsoft Excel\nclose d saving no\nend tell\nend timeout'], timeout=960)


def _one_sheet(src, title, dst):
    """Бусад sheet-ийг устгаж хадгална — style, merge, баганын өргөн хэвээр (ProcessPool-д ажиллана)."""
    wb = load_workbook(src)
    for ws in list(wb.worksheets):
        if ws.title != title:
            wb.remove(ws)
    wb.active = 0
    wb.save(dst)


def split_upload(name, filename, data, user, progress=lambda text: None):
    """Upload (.xlsx / .numbers)-ийг sheet бүрээр тусдаа төсөл болгоно, sheet-ийг нь сонгож layout.json гаргана.
    Нэг sheet-тэй бол нэг төсөл. Үүссэн slug-уудыг буцаана."""
    job = UPLOADS / datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    job.mkdir(parents=True)
    try:
        src = job / ("upload" + Path(filename).suffix.lower())
        src.write_bytes(data)
        if src.suffix == ".numbers":
            progress("Numbers файлыг Excel болгож байна…")
            numbers_to_xlsx(src, job / "upload.xlsx")
            src = job / "upload.xlsx"
        titles = [t for t in load_workbook(src, read_only=True).sheetnames if t not in SKIP_SHEETS]
        if not titles:
            raise ValueError("Тайлангийн sheet олдсонгүй")
        files = [src] if len(titles) == 1 else [job / f"{i:02d}.xlsx" for i in range(len(titles))]
        if len(titles) > 1:
            # Том файлыг sheet бүрт дахин уншдаг тул зэрэг ажиллуулна (20MB, 23 sheet ≈ 2 мин)
            with ProcessPoolExecutor(min(4, os.cpu_count() or 1)) as ex:
                futs = [ex.submit(_one_sheet, src, t, f) for t, f in zip(titles, files)]
                for n, fut in enumerate(as_completed(futs), 1):
                    fut.result()
                    progress(f"Sheet хувааж байна: {n}/{len(titles)}")
        slugs, created = [], now()  # нэг багц = нэг цаг, эс тэгвээс минут солигдоход жагсаалтын дараалал эвдэрнэ
        for i, (t, f) in enumerate(zip(titles, files)):
            progress(f"Тайлан үүсгэж байна: {i + 1}/{len(titles)}")
            multi = len(titles) > 1
            slug = create(t if multi else name, f.read_bytes(), user, batch=name if multi else None, index=i, created=created)
            make_layout(slug, t)
            slugs.append(slug)
        return slugs
    finally:
        shutil.rmtree(job, ignore_errors=True)


def log(slug, user, text):
    m = meta(slug)
    m["log"].append(f"{now()} {user}: {text}")
    save_meta(slug, m)


def read(slug, fname):
    f = pdir(slug) / fname
    return f.read_text(encoding="utf-8") if f.exists() else ""


def write(slug, fname, text, user):
    """Файл хадгална; хуучин хувилбарыг history/-д үлдээнэ. Mapping өөрчлөгдвөл батламж цуцлагдана."""
    assert fname in EDITABLE
    f = pdir(slug) / fname
    if f.exists():
        if f.read_text(encoding="utf-8") == text:
            return
        shutil.copy(f, pdir(slug) / "history" / f"{datetime.now():%Y%m%d-%H%M%S}-{fname}")
    f.write_text(text, encoding="utf-8")
    m = meta(slug)
    if fname.startswith("mapping") and m.get("approved"):
        m["approved"] = None
        m["log"].append(f"{now()} {user}: {fname} өөрчилсөн → mapping-ийн батламж цуцлагдсан")
    else:
        m["log"].append(f"{now()} {user}: {fname} хадгалсан")
    save_meta(slug, m)


# ---------- 1. Excel ----------
def sheets(slug):
    return load_workbook(pdir(slug) / "input.xlsx", read_only=True).sheetnames


def make_layout(slug, sheet):
    d = pdir(slug)
    run([sys.executable, str(SCRIPTS / "excel_to_spec.py"), str(d / "input.xlsx"), str(d / "layout.json")])
    m = meta(slug)
    m["sheet"] = sheet
    save_meta(slug, m)


def structure(slug, max_rows=40):
    """LLM-д явуулах Excel-ийн БҮТЭЦ: толгойн мөрүүдийн текст, merge, багана, өгөгдлийн мөрийн загвар.
    Өгөгдлийн мөрийн утга (нэр, тоо) явахгүй — зөвхөн аль нүд дүүрсэн, bold, өнгө."""
    sh = next(s for s in json.loads(read(slug, "layout.json"))["sheets"] if s["name"] == meta(slug)["sheet"])
    cells = sh["cells"]
    # толгойн төгсгөл: «А Б В» эсвэл 1 2 3 гэсэн баганын дугаартай мөр; олдохгүй бол 15-р мөр
    head_end = 15
    for r in sorted({c["row"] for c in cells}):
        vals = [str(c.get("value", "")).strip() for c in cells if c["row"] == r]
        if sum(v in ("А", "Б", "В", "Г", "1", "2", "3") for v in vals) >= 3:
            head_end = r
            break
    head = [{k: c[k] for k in ("ref", "value", "formula", "bold") if k in c} for c in cells if c["row"] <= head_end]
    body = {}
    for c in cells:
        if head_end < c["row"] <= head_end + max_rows:
            body.setdefault(c["row"], []).append(
                c["ref"].rstrip("0123456789") + ("*" if c.get("bold") else "") + (f"[{c['fill']}]" if c.get("fill") else "")
                + ("=" + c["formula"] if "formula" in c else ""))
    return {"sheet": sh["name"], "dimensions": sh["dimensions"], "header_rows": f"1-{head_end}",
            "merged": [m for m in sh["merged"] if int(re.findall(r"\d+", m)[0]) <= head_end],
            "header_cells": head, "col_widths": sh["col_widths"],
            "body_pattern": {str(r): v for r, v in sorted(body.items())},
            "_note": "body_pattern: дүүрсэн нүдний багана (* = bold, [өнгө], =томьёо). Утгыг санаатай хассан."}


# ---------- 2-3. SQL шалгалт ----------
FORBIDDEN = r"\b(INSERT|UPDATE|DELETE|MERGE|DROP|TRUNCATE|ALTER|GRANT|REVOKE|EXECUTE|BEGIN|DECLARE|COMMIT)\b"


def checks(slug):
    """Автомат шалгалт: lint_sql.py (идэвхтэй мөрийн нөхцөл), зөвшөөрөгдөөгүй команд, параметрийн NVL, mapping.json."""
    res = []
    for fname in ("views.sql", "dataset.sql"):
        sql = read(slug, fname)
        if not sql.strip():
            continue
        code = re.sub(r"--[^\n]*", "", sql).upper()
        bad = sorted(set(re.findall(FORBIDDEN, code)))
        if bad:
            res.append(("❌", fname, "зөвшөөрөгдөөгүй команд: " + ", ".join(bad)))
        if re.search(r"\bCREATE\b(?!\s+OR\s+REPLACE\s+(FORCE\s+)?VIEW)", code):
            res.append(("❌", fname, "зөвхөн CREATE OR REPLACE VIEW зөвшөөрөгдөнө"))
        for p in sorted(set(re.findall(r"\$\{(\w+)\}", sql))):
            if not re.search(r"NVL\(\s*'\$\{" + p + r"\}'", sql):
                res.append(("⚠️", fname, f"параметр ${{{p}}} NVL('${{{p}}}', ...)-гүй — Preview-д хоосон ирж болно"))
        out = run([sys.executable, str(SCRIPTS / "lint_sql.py"), str(pdir(slug) / fname)], check=False)
        for line in out.splitlines():
            if line.strip():
                res.append(("⚠️" if line.startswith("⚠") else "✓", fname, line.lstrip("⚠️✓ ").strip()))
    mj = read(slug, "mapping.json")
    if mj:
        try:
            json.loads(mj)
        except ValueError as e:
            res.append(("❌", "mapping.json", f"JSON алдаа: {e}"))
    return res


# ---------- 5. .cpt + багц ----------
def samples():
    return sorted(p.name for p in SAMPLES.glob("*.cpt"))


def build(slug, sample, user):
    d = pdir(slug)
    m = meta(slug)
    if not m.get("approved"):
        raise ValueError("mapping батлагдаагүй байна")
    if any(level == "❌" for level, *_ in checks(slug)):
        raise ValueError("SQL / mapping.json-д ❌ алдаа байна")
    out = d / "build"
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir()
    sql = read(slug, "dataset.sql")
    paste = "\n".join(l for l in (re.sub(r"\s*--.*$", "", x) for x in sql.splitlines()) if l.strip()) + "\n"
    (out / "dataset_paste.sql").write_text(paste, encoding="utf-8")
    # builder-ийн оролтыг тухайн төслийн файлууд руу чиглүүлнэ
    mj = json.loads(read(slug, "mapping.json"))
    mj.setdefault("excel", {})["file"] = str(d / "input.xlsx")
    mj["excel"]["sheet"] = m["sheet"]
    mj.setdefault("dataset", {})["sql_file"] = str(out / "dataset_paste.sql")
    (out / "mapping.json").write_text(json.dumps(mj, ensure_ascii=False, indent=2), encoding="utf-8")
    name = mj.get("report", slug)
    cpt = out / f"{name}.cpt"
    log_txt = run([sys.executable, str(SCRIPTS / "build_cpt.py"), str(out / "mapping.json"),
                   str(SAMPLES / sample), str(cpt)])
    for f in ("dataset.sql", "views.sql", "mapping.md"):
        if read(slug, f).strip():
            (out / f).write_text(read(slug, f), encoding="utf-8")
    (out / "checklist.md").write_text(checklist(slug, m, name), encoding="utf-8")
    z = d / f"{name}.zip"
    with zipfile.ZipFile(z, "w", zipfile.ZIP_DEFLATED) as zf:
        for f in sorted(out.iterdir()):
            zf.write(f, f"{name}/{f.name}")
    log(slug, user, f"багц үүсгэсэн ({sample}): {log_txt.strip()}")
    return z


def checklist(slug, m, name):
    warn = [f"- [ ] {f}: {t}" for lvl, f, t in checks(slug) if lvl == "⚠️"]
    q = [l for l in read(slug, "mapping.md").splitlines() if "❓" in l]
    return "\n".join([
        f"# {m['name']} — хүний шалгах зүйлс", "",
        f"Mapping баталсан: {m['approved']['by']} ({m['approved']['at']})", "",
        "## DB дээр", "- [ ] views.sql-ийг (байвал) DB дээр ажиллуулсан",
        "- [ ] dataset.sql-ийг тестэлж, мөрийн тоог Excel-ийн жишээтэй тулгасан", "",
        "## Designer дээр", f"- [ ] `{name}.cpt` Designer-т нээгдсэн, `ds1` холболт зөв",
        "- [ ] Preview-ийн «Бүгд» мөр тестийн тоотой таарсан", "",
        "## Lint-ийн анхааруулга", *(warn or ["- байхгүй"]), "",
        "## ❓ Нээлттэй асуулт (mapping.md)", *(q or ["- байхгүй"]), ""])


def run(cmd, check=True, timeout=300):
    p = subprocess.run(cmd, capture_output=True, text=True, cwd=ROOT, timeout=timeout)
    if check and p.returncode != 0:
        raise RuntimeError((p.stdout + p.stderr).strip()[-2000:])
    return p.stdout + p.stderr
