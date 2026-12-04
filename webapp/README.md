# FineReport Agent — дотоод web app

Excel формат upload → mapping батлах → `views.sql` / `dataset.sql` → `.cpt` + zip. CLAUDE.md-ийн pipeline-ийг вэбээр ажиллуулна.

## Урсгал (нэг хуудас, 5 алхам)
1. **Excel** — `.xlsx` / `.numbers` upload → `scripts/excel_to_spec.py` → `layout.json`. Олон sheet-тэй бол sheet бүр тусдаа тайлан болж, sheet нь автоматаар сонгогдоно (background-д; `.numbers`-ийг Numbers app-аар хөрвүүлдэг тул зөвхөн macOS дээр)
2. **Draft** — «Claude-оор draft гаргах» (Claude API, schema-г `schema/*.csv`-ээс tool-оор хайна) эсвэл «Батлагдсан жишээгээр эхлэх» (ТМБ-5)
3. **Mapping ба SQL** — `mapping.md`, `mapping.json`, `views.sql`, `dataset.sql`-ийг засаж хадгална (хуучин хувилбар `history/`-д). **Mapping-ийг батлах** товч — mapping өөрчлөгдвөл батламж автоматаар цуцлагдана
4. **Автомат шалгалт** — `scripts/lint_sql.py` (идэвхтэй мөрийн нөхцөл), DDL/DML хориг, параметрийн `NVL`, mapping.json-ийн JSON
5. **.cpt + багц** — батлагдсан, ❌ алдаагүй үед `scripts/build_cpt.py` → zip (`.cpt`, `dataset.sql`, `dataset_paste.sql`, `mapping.*`, `checklist.md`)

## Хил (CLAUDE.md-ийн хатуу дүрэм хэвээр)
- App DB-д **холбогдохгүй**. SQL-ийг хүн DB дээр ажиллуулна (`scripts/run.sh`)
- Claude руу: `CLAUDE.md`, Excel-ийн **бүтэц** (толгой, merge, аль нүд дүүрсэн — мөрийн утга биш), schema-ийн хайлтын үр дүн, `examples/` (ТМБ-5)
- `webapp/samples/*.cpt` нь `scripts/strip_sample.py`-гаар бодит өгөгдлийг (`RowData`) хассан хувилбар

## Локалд ажиллуулах
```bash
python3.14 -m venv webapp/.venv && webapp/.venv/bin/pip install -r webapp/requirements.txt
webapp/.venv/bin/uvicorn app:app --app-dir webapp --port 8000
```
http://localhost:8000. Claude draft-д `ANTHROPIC_API_KEY` (байгууллагын эрх) хэрэгтэй; байхгүй бол «жишээгээр эхлэх» + гараар засах замаар ажиллана.

## Дотоод серверт (Docker)
```bash
python3 scripts/strip_sample.py samples/<x>.cpt webapp/samples/<x>.cpt   # sample бүрт
docker build -f webapp/Dockerfile -t fr-agent .
docker run -d -p 8000:8000 -e FR_USERS="нэр:нууцүг,нэр2:нууцүг2" -e ANTHROPIC_API_KEY -v fr-data:/app/webapp/data fr-agent
```
- `FR_USERS` — HTTP Basic нэвтрэлт; хоосон бол нэвтрэлтгүй (зөвхөн локал туршилт). HTTPS-ийг reverse proxy (nginx) дээр
- Өгөгдөл: `/app/webapp/data/projects/<тайлан>/` (volume)
- Schema шинэчлэх: `schema/README.md`-ийн query-гаар CSV гаргаад image-ийг дахин build хийнэ

## Файлууд
| Файл | Юу хийдэг |
|---|---|
| `app.py` | FastAPI дэлгэцүүд, нэвтрэлт, background draft |
| `pipeline.py` | Төслийн хавтас, хувилбар, шалгалт, build — `scripts/`-ийг дууддаг |
| `llm.py` | Claude (`claude-opus-5-5`) tool loop: `search_schema`, `get_table`, `get_view_sql` → JSON draft |
| `examples/` | Батлагдсан ТМБ-5 (mapping.md/json, dataset.sql) — Claude-ийн жишээ ба «жишээгээр эхлэх» |
