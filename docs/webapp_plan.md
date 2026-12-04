# FineReport Agent → дотоод web app (төлөвлөгөө, 2026-10-19)

**Зорилго:** компанийн ажилтан Excel формат upload хийгээд → mapping батлаад → `views.sql` + `dataset.sql` + `report.cpt` + `checklist.md` (zip) татаж авна.
Одоогийн Claude Code + `CLAUDE.md` workflow-г яг хэвээр нь вэб болгоно; шинэ логик зохиохгүй.

## Хатуу хил (одоогийн дүрэм хэвээр)
- App **DB-д холбогдохгүй**. SQL-ийг хүн DB дээр ажиллуулна. Schema-г админ `schema/*.csv`-ээр upload хийж шинэчилнэ.
- App нууц үг, connection string хадгалахгүй. Excel-ийн **зөвхөн бүтэц** (толгой, merge, формат) LLM руу явна; утга (хувь хүний мэдээлэл) явахгүй — `excel_to_spec.py` түүврийн утгыг тайрна.
- `.cpt`-д `<RowData>` хэзээ ч орохгүй, dataset XML-ээр зохиогдохгүй (`ds1`-г хэрэглэгч Designer-т үүсгэнэ).
- Дотоод сүлжээнд л ажиллана. Гадагш гарах цорын ганц холбоо: Claude API (байгууллагын эрх) — ITC зөвшөөрөл шаардлагатай.

## Урсгал (pipeline-ийн алхам = дэлгэц)

| # | Дэлгэц | Хийдэг зүйл | Одоогийн эх код |
|---|---|---|---|
| 1 | Upload | .xlsx + sheet сонгох → `layout.json` | `scripts/excel_to_spec.py` |
| 2 | Mapping | LLM mapping draft (schema CSV-ээс хайж) → хүснэгтээр засах, ❓ мөрийг шийдэх → **Батлах** товч | CLAUDE.md §2 |
| 3 | SQL | `views.sql`, `dataset.sql` үүсгэх → **SQL lint** (доор) → засах | CLAUDE.md §3–4 |
| 4 | Template | `samples/`-ийн .cpt загвар сонгох → `report.cpt` | `scripts/build_tmb5.py` (ерөнхийлөх хэрэгтэй) |
| 5 | Татах | zip: SQL + .cpt + checklist + test SQL | `checklist.md` загвар |

Алхам бүр хувилбартай хадгалагдана (хэн, хэзээ баталсан). Батлаагүй mapping-аас SQL үүсгэхгүй.

## Автомат шалгалт (LLM-ээс хамааралгүй, заавал)
1. **Идэвхтэй мөрийн нөхцөл** — `scripts/lint_sql.py` (өнөөдөр бичсэн). Schema-д `STATUS`/`EFFECTIVE_*_DATE` баганатай хүснэгт бүрт нөхцөл байхгүй бол ⚠️. Comment-оор тайлбарласан үл хамаарлыг (жишээ: «хасагдсан» CTE) хүн зөвшөөрнө.
2. Зохиосон хүснэгт/багана — SQL дахь нэр бүр `schema/columns.csv`-д байгаа эсэх.
3. Зөвхөн SELECT/WITH, `CREATE OR REPLACE VIEW` — өөр DDL/DML бол татгалзана.
4. Параметр бүр `NVL('${p}', ...)`-тэй эсэх (Preview-д хоосон ирдэг).
5. `.cpt`: XML valid, `<RowData>` байхгүй, бүх `columnName` dataset-ийн SELECT-д байгаа.

## Техник (санал)
- **Backend:** Python FastAPI — одоогийн скриптүүд Python тул шууд импортлоно. Claude API (`claude-opus-5-5` mapping/SQL-д), system prompt = `CLAUDE.md` + schema-аас хамааралтай хүснэгтийн хэсэг (бүх 9,900 мөрийг биш).
- **Frontend:** серверээс render хийх энгийн HTML (HTMX) — 5 дэлгэц, дотоод хэрэглээнд React шаардлагагүй.
- **Хадгалалт:** SQLite + файлын хавтас (`projects/<id>/<алхам>/v<n>`). Хэрэглэгч олон болбол Postgres.
- **Нэвтрэлт:** компанийн AD/LDAP эсвэл reverse proxy-ийн SSO. Эрх: хэрэглэгч / админ (schema, sample .cpt шинэчлэх).
- **Байршуулах:** дотоод сервер дээр Docker нэг контейнер.

## Хамгийн том ажил: ерөнхий .cpt builder
`build_tmb5.py` нь ТМБ-5-д хатуу бичигдсэн (`MERGES`, `DATA_COLS`, `GROUPS`). Web app-аас өмнө:
- merge-ийг `layout.json`-оос, багана→нүдийг батлагдсан `mapping.json`-оос, бүлгийн шүүлтийг mapping-ийн «бүлэглэл» хэсгээс уншдаг болгох.
- ТМБ-5-аар regression: шинэ builder гаргасан .cpt нь одоогийн `tmb5_license_2026.cpt`-тэй (ds1-ээс бусдаар) ижил байх.
- 2 дахь тайлан дээр (өөр бүтэцтэй) туршиж байж web app-д оруулна.

## Төлөв (2026-10-19)
- ✅ MVP бичигдсэн: `webapp/` (FastAPI). ТМБ-5-аар end-to-end тест: upload → жишээ → батлах → build → .cpt нь `output/tmb5_final/`-тай яг ижил (uuid-ээс бусад)
- ✅ Ерөнхий builder `scripts/build_cpt.py` + `mapping.json`; sample цэвэрлэгч `scripts/strip_sample.py`
- ⏳ Claude draft (`webapp/llm.py`) кодын түвшинд шалгагдсан, API түлхүүргүй тул бодит дуудлагаар туршаагүй
- ⏳ Хоёр дахь (өөр бүтэцтэй) тайлан дээр туршаагүй — builder-ийн ерөнхий байдал баталгаажаагүй

## Үе шат
1. **Одоо (local):** lint-ийг pipeline-д нэмсэн ✓. mapping.md → `mapping.json` (машин уншдаг) болгох. Ерөнхий builder.
2. **MVP (1 хэрэглэгч, дотоод сервер):** Upload → Mapping батлах → SQL + lint → .cpt → zip.
3. **Хуваалцах:** нэвтрэлт, төслийн жагсаалт, хувилбар, тайлан бүрийн «Сурсан дүрмүүд»-ийг CLAUDE.md-д буцааж нэгтгэх (админ батална).

## Нээлттэй асуулт (хүн шийдэх)
- ❓ ITC: Excel толгой + schema-г Claude API руу илгээх зөвшөөрөл; байгууллагын API эрх.
- ❓ Хэдэн хэрэглэгч, AD/LDAP байгаа эсэх, ямар сервер дээр.
- ❓ Schema CSV-г хэр давтамжтай шинэчлэх (гараар upload уу, эсвэл DBA сар бүр өгөх үү).
- ❓ `samples/`-д өөр төрлийн (жагсаалт, cross-tab) .cpt жишээ — builder-ийг ерөнхийлөхөд хэрэгтэй.
