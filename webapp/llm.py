"""Claude-оор mapping + SQL draft гаргах. DB-д холбогдохгүй: schema-г зөвхөн schema/*.csv-ээс tool-оор хайна.
Claude руу явдаг зүйл: CLAUDE.md, Excel-ийн бүтэц (утгагүй), schema-ийн хайлтын үр дүн, examples/ дахь батлагдсан жишээ.
"""
import csv, json, re
from functools import lru_cache
from pathlib import Path

import anthropic

from pipeline import ROOT

MODEL = "claude-opus-5-5"
EXAMPLES = Path(__file__).resolve().parent / "examples"
MAX_TURNS = 30

TOOLS = [
    {"name": "search_schema",
     "description": "schema/columns.csv-ээс хүснэгт, багана, тайлбарт regex (том жижиг үсэг ялгахгүй) хайна. "
                    "Монгол тайлбар болон англи нэрээр хоёуланг нь хайж үз. Хамгийн ихдээ 60 мөр буцаана.",
     "input_schema": {"type": "object", "properties": {"pattern": {"type": "string"}}, "required": ["pattern"],
                      "additionalProperties": False}},
    {"name": "get_table",
     "description": "Нэг хүснэгт эсвэл view-ийн бүх багана (нэр, төрөл, тайлбар).",
     "input_schema": {"type": "object", "properties": {"table": {"type": "string"}}, "required": ["table"],
                      "additionalProperties": False}},
    {"name": "get_view_sql",
     "description": "schema/views.csv-ээс view-ийн SQL текст (одоо байгаа логик, join-ийг харахад).",
     "input_schema": {"type": "object", "properties": {"view": {"type": "string"}}, "required": ["view"],
                      "additionalProperties": False}},
]

OUTPUT = {"type": "json_schema", "schema": {
    "type": "object", "additionalProperties": False,
    "required": ["mapping_md", "mapping_json", "views_sql", "dataset_sql", "notes"],
    "properties": {
        "mapping_md": {"type": "string", "description": "CLAUDE.md §2-ийн mapping.md (хүснэгт, grain, параметр, join, ❓)"},
        "mapping_json": {"type": "string", "description": "scripts/build_cpt.py-ийн оролт, жишээний бүтэцтэй ижил JSON текст"},
        "views_sql": {"type": "string", "description": "Хэрэгтэй бол CREATE OR REPLACE VIEW; эс бөгөөс хоосон"},
        "dataset_sql": {"type": "string", "description": "FineReport ds1-ийн query, параметр ${p} хэлбэрээр"},
        "notes": {"type": "string", "description": "Хүнд хэлэх товч тэмдэглэл: таамаглал, ❓, шалгах зүйл"}}}}


@lru_cache
def _columns():
    with open(ROOT / "schema" / "columns.csv", encoding="utf-8") as f:
        return [r for r in csv.DictReader(f) if r.get("TABLE_NAME") and r.get("COLUMN_NAME")]


@lru_cache
def _views():
    p = ROOT / "schema" / "views.csv"
    if not p.exists():
        return {}
    with open(p, encoding="utf-8") as f:
        return {list(r.values())[0].upper(): list(r.values())[1] for r in csv.DictReader(f)}


def _fmt(r):
    return f'{r["TABLE_NAME"]}.{r["COLUMN_NAME"]} {r["DATA_TYPE"]} — {(r["COMMENTS"] or "")[:120]}'


def run_tool(name, args):
    try:
        if name == "search_schema":
            rx = re.compile(args["pattern"], re.I)
            hits = [_fmt(r) for r in _columns() if rx.search(f'{r["TABLE_NAME"]} {r["COLUMN_NAME"]} {r["COMMENTS"]}')]
            return "\n".join(hits[:60]) + (f"\n… нийт {len(hits)} мөр, pattern-аа нарийсга" if len(hits) > 60 else "") or "олдсонгүй"
        if name == "get_table":
            rows = [_fmt(r) for r in _columns() if r["TABLE_NAME"].upper() == args["table"].upper()]
            return "\n".join(rows) or "ийм хүснэгт schema-д алга — зохиож болохгүй"
        if name == "get_view_sql":
            return _views().get(args["view"].upper(), "ийм view schema/views.csv-д алга")[:20000]
    except re.error as e:
        return f"regex алдаа: {e}"
    return "үл мэдэгдэх tool"


def _system():
    ex = "\n\n".join(f"### examples/{p.name}\n```\n{p.read_text(encoding='utf-8')}\n```" for p in sorted(EXAMPLES.glob("*")))
    return [
        {"type": "text", "text": (ROOT / "CLAUDE.md").read_text(encoding="utf-8")},
        {"type": "text", "text":
            "Чи дотоод web app-ын ард ажиллаж байна. Хэрэглэгч Excel формат upload хийсэн; түүний БҮТЭЦ (утгагүй) доор ирнэ.\n"
            "Даалгавар: CLAUDE.md-ийн pipeline-ийн 2–4-р алхмыг нэг дор draft болгох — mapping.md, mapping.json, views.sql, dataset.sql.\n"
            "- Schema-г search_schema / get_table / get_view_sql tool-оор хай. Tool-оос олдоогүй хүснэгт, баганыг ХЭЗЭЭ Ч бичихгүй — ❓ ОЛДСОНГҮЙ гэж тэмдэглэ.\n"
            "- Хүснэгт бүрт идэвхтэй мөрийн нөхцөл (CLAUDE.md «Сурсан дүрмүүд»), параметр бүр NVL('${p}', ...).\n"
            "- mapping.json нь examples/mapping.json-ийн бүтцийг яг дагана (түлхүүрүүд ижил). excel.file, dataset.sql_file-ийг app өөрөө тавина.\n"
            "- Хүн mapping-ийг батлахаас өмнө ажиллахгүй гэдгийг санаж, тодорхойгүй бүхнийг ❓ / ТААМАГЛАЛ гэж тод бич.\n"
            "- Хариултаа заасан JSON бүтцээр, Монгол хэлээр.\n\n"
            "Батлагдсан жишээ (ТМБ-5):\n\n" + ex,
         "cache_control": {"type": "ephemeral"}},
    ]


def draft(structure, extra=""):
    """Tool loop. Буцаах: (dict, usage-ийн товч). Алдаа бол RuntimeError."""
    client = anthropic.Anthropic()
    messages = [{"role": "user", "content":
                 "Excel-ийн бүтэц:\n```json\n" + json.dumps(structure, ensure_ascii=False, indent=1) + "\n```"
                 + (f"\n\nХэрэглэгчийн нэмэлт тайлбар: {extra}" if extra.strip() else "")}]
    used = {"in": 0, "out": 0, "cache_read": 0, "turns": 0}
    for _ in range(MAX_TURNS):
        with client.beta.messages.stream(
            model=MODEL, max_tokens=64000, system=_system(), tools=TOOLS, messages=messages,
            thinking={"type": "adaptive"}, output_config={"effort": "high", "format": OUTPUT},
            betas=["server-side-fallback-2026-07-01"], fallbacks="default",
        ) as stream:
            resp = stream.get_final_message()
        used["turns"] += 1
        used["in"] += resp.usage.input_tokens
        used["out"] += resp.usage.output_tokens
        used["cache_read"] += resp.usage.cache_read_input_tokens or 0
        if resp.stop_reason == "refusal":
            raise RuntimeError(f"Claude татгалзсан: {getattr(resp.stop_details, 'category', None)}")
        if resp.stop_reason == "max_tokens":
            raise RuntimeError("хариулт max_tokens-д хүрч тасарсан")
        calls = [b for b in resp.content if b.type == "tool_use"]
        messages.append({"role": "assistant", "content": resp.content})
        if not calls:
            text = next((b.text for b in resp.content if b.type == "text"), "")
            return json.loads(text), used
        messages.append({"role": "user", "content": [
            {"type": "tool_result", "tool_use_id": c.id, "content": run_tool(c.name, c.input)} for c in calls]})
    raise RuntimeError(f"{MAX_TURNS} алхамд дуусаагүй")
