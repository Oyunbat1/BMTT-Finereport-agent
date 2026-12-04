"""FineReport Agent — дотоод web app.
Урсгал: Excel upload → sheet сонгох → Claude draft (эсвэл гараар) → mapping батлах → SQL шалгалт → .cpt + zip.
Ажиллуулах: webapp/.venv/bin/uvicorn app:app --app-dir webapp --host 0.0.0.0 --port 8000
Нэвтрэлт: FR_USERS="нэр:нууцүг,нэр2:нууцүг2" (тохируулаагүй бол нэвтрэлтгүй, хэрэглэгч = local).
"""
import html, os, secrets, threading, traceback

from fastapi import Depends, FastAPI, File, Form, HTTPException, UploadFile
from fastapi.responses import FileResponse, HTMLResponse, RedirectResponse
from fastapi.security import HTTPBasic, HTTPBasicCredentials
from fastapi.staticfiles import StaticFiles

import pipeline as P

app = FastAPI(title="FineReport Agent")
app.mount("/static", StaticFiles(directory=os.path.join(os.path.dirname(__file__), "static")), name="static")  # БМТТ лого
USERS = dict(u.split(":", 1) for u in os.environ.get("FR_USERS", "").split(",") if ":" in u)
basic = HTTPBasic(auto_error=False)
DRAFTS = {}  # slug -> "running" | "error: ..." (процесс доторх төлөв)
UPLOADS = {}  # job id -> {name, status, error, slugs} — олон sheet-тэй upload-ийн явц (процесс доторх)


def user(cred: HTTPBasicCredentials | None = Depends(basic)):
    if not USERS:
        return "local"
    if cred and cred.username in USERS and secrets.compare_digest(cred.password, USERS[cred.username]):
        return cred.username
    raise HTTPException(401, "Нэвтрэх шаардлагатай", headers={"WWW-Authenticate": "Basic"})


e = html.escape
HELP = {  # файл бүрийн агуулга — ихэвчлэн 2-р алхмын draft бөглөнө, хүн шалгаж засна
    "mapping.md": "Хүн уншиж батлах mapping: Excel багана → утга → DB хүснэгт.багана → нөхцөл → итгэл (өндөр/дунд/❓), "
                  "тайлангийн grain (нэг мөр = юу), параметр, join-ын зам, нээлттэй асуулт.",
    "mapping.json": "build_cpt.py-ийн оролт (машин уншдаг): Excel-ийн merge, багана → dataset багана, бүлэглэл, нийлбэр, style. "
                    "Бүтэц нь examples/mapping.json (ТМБ-5)-тэй ижил.",
    "views.sql": "Хэрэгтэй бол CREATE OR REPLACE VIEW (хүн DB дээр ажиллуулна). Ихэнх тайланд хоосон байж болно.",
    "dataset.sql": "FineReport ds1-ийн SELECT. Параметр ${p} хэлбэрээр, NVL('${p}', 'анхдагч')-тай; хүснэгт бүрт STATUS='A' + SYSDATE effective нөхцөл.",
}
CSS = """
:root{--bg:#f5f7fb;--card:#fff;--ink:#172b4d;--mute:#5b6f8f;--line:#e3e9f2;--acc:#123b6d;--acc-d:#0d315c;--soft:#e6eef8;
--gold:#ffd400;--ring:#2f6fc4;--ok:#047857;--ok-bg:#e7f6ef;--warn:#c2410c;--warn-bg:#fdf0e7;--bad:#cf1322;--bad-bg:#fdecee}
*{box-sizing:border-box}body{margin:0;font:15px/1.55 Inter,system-ui,-apple-system,"Segoe UI",sans-serif;background:var(--bg);color:var(--ink);
min-height:100vh;display:flex;flex-direction:column;-webkit-font-smoothing:antialiased}
h1,h2,h3{font-family:Manrope,Inter,sans-serif;letter-spacing:-.015em}code,pre,textarea{font-family:"JetBrains Mono",ui-monospace,Menlo,monospace}
a{color:var(--ring)}:focus-visible{outline:2px solid var(--ring);outline-offset:2px}
svg.i{width:18px;height:18px;flex:none;fill:none;stroke:currentColor;stroke-width:1.75;stroke-linecap:round;stroke-linejoin:round}
main{width:100%;max-width:1120px;margin:0 auto;padding:40px 20px 64px;flex:1}
.head{display:flex;align-items:flex-end;justify-content:space-between;gap:16px;flex-wrap:wrap;margin-bottom:28px}
.head h1{font:800 clamp(1.75rem,3.4vw,2.25rem)/1.1 Manrope,sans-serif;letter-spacing:-.03em;margin:0}
.head p{margin:6px 0 0;color:var(--mute)}
.back{display:inline-flex;align-items:center;gap:6px;font-size:14px;color:var(--mute);text-decoration:none;margin-bottom:12px}.back:hover{color:var(--ink)}
section{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:24px;margin-bottom:16px}
h2{display:flex;align-items:center;gap:10px;margin:0 0 16px;font-size:18px}h2 small{color:var(--mute);font:400 14px Inter,sans-serif;letter-spacing:0}
textarea{width:100%;min-height:300px;font-size:13px;line-height:1.5;border:1px solid var(--line);border-radius:10px;padding:12px 14px;color:var(--ink);background:#fbfcfe;resize:vertical}
input,select,button{font:inherit;font-size:14px;height:40px;padding:0 14px;border:1px solid var(--line);border-radius:10px;color:var(--ink);background:#fff}
input:focus,select:focus,textarea:focus{outline:none;border-color:var(--ring);box-shadow:0 0 0 3px rgba(47,111,196,.15)}
button{display:inline-flex;align-items:center;gap:8px;background:var(--acc);color:#fff;border-color:var(--acc);font-weight:600;cursor:pointer;transition:background .15s}
button:hover:not(:disabled){background:var(--acc-d)}
button.sec{background:#fff;color:var(--ink);border-color:var(--line)}button.sec:hover:not(:disabled){background:var(--bg)}
button:disabled{opacity:.45;cursor:not-allowed}
table{border-collapse:collapse;width:100%;font-size:14px}td,th{border-bottom:1px solid var(--line);padding:12px;text-align:left;vertical-align:top}
th{color:var(--mute);font-weight:500;font-size:13px;padding-top:0}tr:last-child td{border-bottom:0}
.ok{color:var(--ok)}.warn{color:var(--warn)}.bad{color:var(--bad)}.mute{color:var(--mute)}
.pill{display:inline-flex;align-items:center;gap:6px;font-size:12px;font-weight:600;border-radius:999px;padding:3px 10px;white-space:nowrap;background:var(--soft);color:var(--acc)}
.pill:before{content:"";width:6px;height:6px;border-radius:50%;background:currentColor}
.pill.ok{background:var(--ok-bg);color:var(--ok)}.pill.warn{background:var(--warn-bg);color:var(--warn)}.pill.bad{background:var(--bad-bg);color:var(--bad)}
.pill.mute{background:var(--bg);color:var(--mute)}
.note{display:flex;align-items:center;gap:10px;font-size:14px;border-radius:10px;padding:10px 14px;margin:0 0 12px;background:var(--warn-bg);color:var(--warn)}
.note.bad{background:var(--bad-bg);color:var(--bad)}.note.info{background:var(--soft);color:var(--acc)}
.tabs{display:flex;gap:2px;flex-wrap:wrap;margin-bottom:12px;border-bottom:1px solid var(--line)}
.tabs a{padding:8px 14px;margin-bottom:-1px;border-bottom:2px solid transparent;text-decoration:none;color:var(--mute);font:500 13px "JetBrains Mono",monospace}
.tabs a:hover{color:var(--ink)}.tabs a.on{color:var(--acc);border-color:var(--acc)}
.row{display:flex;gap:8px;align-items:center;flex-wrap:wrap}pre{white-space:pre-wrap;font-size:13px;margin:0}
.step{display:inline-grid;place-items:center;width:26px;height:26px;border-radius:50%;background:var(--soft);color:var(--acc);font:700 13px Manrope,sans-serif}
.hint{font-size:13px;color:var(--mute);margin:10px 0 0}
.drop{flex:1;min-width:240px;display:flex;align-items:center;gap:12px;height:40px;padding:0 14px;border:1px dashed #b8c6dc;border-radius:10px;
color:var(--mute);font-size:14px;cursor:pointer;transition:border-color .15s,background .15s}
.drop:hover,.drop:focus-within{border-color:var(--ring);background:#f8fbff;color:var(--ink)}.drop input{position:absolute;opacity:0;width:1px;height:1px}
.drop b{color:var(--acc);font-weight:600}.drop.has{border-style:solid;color:var(--ink)}
.upload{display:grid;grid-template-columns:minmax(180px,260px) 1fr auto;gap:10px}
.list td:first-child a{color:var(--ink);font-weight:600;text-decoration:none}.list td:first-child a:hover{color:var(--acc)}
.list tr:hover td{background:#fafbfe}.num{font-variant-numeric:tabular-nums;color:var(--mute)}
.empty{text-align:center;color:var(--mute);padding:32px}
.log{list-style:none;margin:0;padding:0;font:12.5px/1.7 "JetBrains Mono",monospace;color:var(--mute)}
footer{border-top:1px solid var(--line);background:#fff;color:var(--mute);font-size:13px}
footer .in{max-width:1120px;margin:0 auto;padding:16px 20px;display:flex;gap:8px;align-items:center;flex-wrap:wrap}
footer img{height:22px;width:auto}
@media(max-width:640px){main{padding-top:28px}section{padding:18px;overflow-x:auto}.upload{grid-template-columns:1fr}.lh .brand b{display:none}
.lh nav{margin-left:auto}.list th:nth-child(3),.list td:nth-child(3){display:none}td,th{padding:10px 8px}}
.lh{position:sticky;top:0;z-index:10;background:rgba(255,255,255,.8);backdrop-filter:saturate(1.4) blur(14px);border-bottom:1px solid var(--line)}
.lh .in{max-width:1120px;margin:0 auto;padding:0 20px;height:64px;display:flex;align-items:center;gap:28px}
.lh .brand{display:flex;align-items:center;gap:10px;text-decoration:none;color:var(--ink)}
.lh .brand img{height:34px;width:auto}.lh .brand b{font:700 15px Manrope,sans-serif;border-left:1px solid var(--line);padding-left:10px}
.lh nav{display:flex;gap:24px}.lh nav a{color:var(--mute);text-decoration:none;font-size:14px}.lh nav a:hover{color:var(--ink)}
.btn{display:inline-flex;align-items:center;gap:8px;height:44px;padding:0 20px;border-radius:10px;font:600 15px Inter,sans-serif;text-decoration:none;
transition:background .15s,transform .15s}
.btn.pri{background:var(--acc);color:#fff}.btn.pri:hover{background:var(--acc-d)}
.btn.ghost{color:var(--ink);border:1px solid var(--line);background:#fff}.btn.ghost:hover{background:var(--bg)}
.btn.gold{background:var(--gold);color:var(--ink)}.btn.gold:hover{background:#f6c615}
.btn:active{transform:translateY(1px)}.lh .btn{height:38px;padding:0 16px;font-size:14px;margin-left:auto}
.lh nav a.on{color:var(--ink);font-weight:600}
"""
# Inter (текст), Manrope (гарчиг), JetBrains Mono (код) — cyrillic-тэй. Интернетгүй дотоод сүлжээнд system фонт руу буцна.
FONTS = ('<link rel="preconnect" href="https://fonts.googleapis.com"><link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>'
         '<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600&family=JetBrains+Mono:wght@400;500'
         '&family=Manrope:wght@600;700;800&display=swap">')
LANDING_CSS = """
body{background:#fff}body>main{max-width:none;margin:0;padding:0}
section{background:none;border:0;border-radius:0;padding:0;margin:0;box-shadow:none}
.hero{position:relative;min-height:calc(100svh - 64px);display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center;
padding:72px 20px 88px;overflow:hidden}
.hero:before{content:"";position:absolute;inset:0;z-index:-1;
background:linear-gradient(var(--line) 1px,transparent 1px) 0 0/96px 32px,linear-gradient(90deg,var(--line) 1px,transparent 1px) 0 0/96px 32px;
mask:radial-gradient(ellipse 60% 55% at 50% 45%,#000 10%,transparent 75%);-webkit-mask:radial-gradient(ellipse 60% 55% at 50% 45%,#000 10%,transparent 75%);opacity:.7}
.hero h1{font:800 clamp(2.5rem,7vw,5.25rem)/1.02 Manrope,sans-serif;letter-spacing:-.035em;margin:0;max-width:16ch;text-wrap:balance;color:var(--acc)}
.hero h1 span{color:var(--ink)}
.hero p{font-size:clamp(1rem,1.6vw,1.2rem);color:var(--mute);max-width:52ch;margin:24px 0 36px;text-wrap:pretty}
.cta{display:flex;gap:12px;flex-wrap:wrap;justify-content:center}
.flow{margin-top:64px;width:min(680px,100%);position:relative;display:grid;grid-template-columns:repeat(5,1fr)}
.flow:before{content:"";position:absolute;left:10%;right:10%;top:7px;height:1px;background:var(--line)}
.flow i{position:absolute;top:3px;left:10%;width:9px;height:9px;border-radius:50%;background:var(--gold);box-shadow:0 0 0 4px rgba(255,212,0,.25);
animation:travel 6s cubic-bezier(.65,0,.35,1) infinite}
@keyframes travel{0%{left:10%;opacity:0}6%{opacity:1}88%{opacity:1}100%{left:calc(90% - 9px);opacity:0}}
@media(prefers-reduced-motion:reduce){.flow i{animation:none;left:calc(90% - 9px)}}
.flow span{position:relative;display:flex;flex-direction:column;align-items:center;gap:10px;font:500 12px "JetBrains Mono",monospace;color:var(--mute)}
.flow span:before{content:"";width:15px;height:15px;border-radius:50%;background:#fff;border:1px solid #b8c6dc}
.flow span:last-child:before{background:var(--acc);border-color:var(--acc)}
.say{max-width:1120px;margin:0 auto;padding:112px 20px}
.say p{font:700 clamp(1.6rem,3.6vw,2.75rem)/1.2 Manrope,sans-serif;letter-spacing:-.025em;margin:0;max-width:30ch;text-wrap:balance}
.say p span{color:#9aa9c2}
.how{background:var(--bg);border-block:1px solid var(--line)}
.how .in,.rules{max-width:1120px;margin:0 auto;padding:96px 20px}
.how h2,.rules h2{font:700 clamp(1.6rem,3vw,2.25rem)/1.15 Manrope,sans-serif;letter-spacing:-.025em;margin:0 0 40px;max-width:24ch}
.how ol{list-style:none;margin:0;padding:0;counter-reset:s;border-top:1px solid var(--line)}
.how li{counter-increment:s;display:grid;grid-template-columns:48px 1fr 1.4fr auto;gap:24px;align-items:baseline;padding:22px 0;border-bottom:1px solid var(--line)}
.how li:before{content:counter(s);font:500 13px "JetBrains Mono",monospace;color:var(--mute)}
.how li b{font:700 18px Manrope,sans-serif}.how li p{margin:0;color:var(--mute)}
.how li code{font-size:12px;color:var(--acc);background:#fff;border:1px solid var(--line);border-radius:6px;padding:3px 8px;white-space:nowrap}
.how li.you b:after{content:"Та";margin-left:10px;font:600 11px Inter,sans-serif;background:var(--gold);color:var(--ink);border-radius:999px;padding:2px 8px;vertical-align:3px}
.rules dl{display:grid;grid-template-columns:repeat(3,1fr);gap:40px;margin:0}
.rules dt{font:700 18px Manrope,sans-serif;margin-bottom:8px;padding-top:16px;border-top:2px solid var(--acc)}.rules dd{margin:0;color:var(--mute)}
.end{background:var(--acc);color:#fff}
.end .in{max-width:1120px;margin:0 auto;padding:80px 20px;display:flex;align-items:center;justify-content:space-between;gap:24px;flex-wrap:wrap}
.end h2{font:700 clamp(1.6rem,3vw,2.25rem)/1.15 Manrope,sans-serif;letter-spacing:-.025em;margin:0;max-width:20ch}
.end p{margin:8px 0 0;color:rgba(255,255,255,.75)}
@media(max-width:760px){.lh nav{display:none}.how li{grid-template-columns:32px 1fr;gap:6px 12px}.how li p,.how li code{grid-column:2}
.how li code{justify-self:start;margin-top:6px}.rules dl{grid-template-columns:1fr;gap:28px}.say,.how .in,.rules{padding-block:72px}}
@media(max-width:420px){.flow span{font-size:10px}.lh .brand b{display:none}}
"""


def icon(d):  # lucide-тэй ижил 24px stroke icon
    return f'<svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="{d}"/></svg>'


I_UP = icon("M12 15V3m0 0L7 8m5-5 5 5M4 15v4a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-4")
I_BACK = icon("M19 12H5m0 0 6 6m-6-6 6-6")
I_DOWN = icon("M12 3v12m0 0 5-5m-5 5-5-5M4 17v2a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-2")
I_SPARK = icon("M12 3v4m0 10v4M3 12h4m10 0h4M6.3 6.3l2.8 2.8m5.8 5.8 2.8 2.8m0-11.4-2.8 2.8m-5.8 5.8-2.8 2.8")
LEVEL = {"❌": ("bad", "Алдаа"), "⚠️": ("warn", "Анхаар"), "✓": ("ok", "Зөв")}  # P.checks()-ийн түвшин → pill


def page(title, body, refresh=False):
    secs = 10 if refresh is True else refresh  # True = 10 сек, эсвэл секундээр
    r = f'<meta http-equiv="refresh" content="{secs}">' if secs else ""
    return HTMLResponse(f"""<!doctype html><html lang="mn"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">{r}<title>{e(title)} | БМТТ FineReport Agent</title>
<link rel="icon" href="/static/itc-mark.png">{FONTS}<style>{CSS}</style></head>
<body><header class="lh"><div class="in"><a class="brand" href="/">
<img src="/static/itc-logo.png" alt="Боловсролын мэдээллийн технологийн төв"><b>FineReport Agent</b></a>
<nav><a href="/">Нүүр</a><a class="on" href="/app">Тайлангууд</a></nav></div></header>
<main>{body}</main>
<footer><div class="in"><img src="/static/itc-mark.png" alt="">
<span>© Боловсролын мэдээллийн технологийн төв · Дотоод хэрэглээнд. App DB-д холбогдохгүй.</span></div></footer></body></html>""")


STEPS = [  # (алхам, тайлбар, гаралт, хүн батлах эсэх) — CLAUDE.md-ийн pipeline
    ("Excel оруулна", "Маягтаа upload хийж sheet-ээ сонгоно. Толгой, merge, нийлбэрийг уншина.", "layout.json", False),
    ("Mapping ноороглоно", "Excel багана бүрийг DB-ийн хүснэгт, баганатай холбож, итгэлийн түвшинг тэмдэглэнэ.", "mapping.md", False),
    ("Та батална", "❓ мөрүүдийг шийдэж, mapping-ийг батална. Батлахаас өмнө SQL үүсэхгүй.", "mapping.json", True),
    ("SQL бичнэ", "Идэвхтэй мөрийн нөхцөл, параметрийн NVL-тэй dataset бичээд автоматаар шалгана.", "dataset.sql", False),
    ("Template угсарна", "Нүд бүрийг ds1-д холбож, бүлэглэл, нийлбэр, форматтай .cpt үүсгэнэ.", "report.cpt", False),
]
RULES = [
    ("DB-д холбогдохгүй", "SQL-ийг зөвхөн файлаар өгнө. Та шалгаад өөрөө ажиллуулна."),
    ("Зөвхөн бүтэц явна", "Excel-ийн толгой, merge, формат л уншигдана. Мөрийн утга, хувь хүний мэдээлэл явахгүй."),
    ("Шийдвэр хүнд", "Таамаглал бүр тэмдэглэгдэнэ. Mapping-ийг батлахаас өмнө дараагийн алхам эхлэхгүй."),
]


@app.get("/")
def landing():
    steps = "".join(f'<li class="{"you" if you else ""}"><b>{e(t)}</b><p>{e(d)}</p><code>{e(o)}</code></li>' for t, d, o, you in STEPS)
    rules = "".join(f"<div><dt>{e(t)}</dt><dd>{e(d)}</dd></div>" for t, d in RULES)
    flow = "".join(f"<span>{x}</span>" for x in ("xlsx", "mapping", "sql", "dataset", ".cpt"))
    return HTMLResponse(f"""<!doctype html><html lang="mn"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>FineReport Agent | БМТТ</title>
<meta name="description" content="Excel маягтаас FineReport тайлан бэлтгэх БМТТ-ийн дотоод агент.">
<link rel="icon" href="/static/itc-mark.png">{FONTS}<style>{CSS}{LANDING_CSS}</style></head><body>
<header class="lh"><div class="in"><a class="brand" href="/"><img src="/static/itc-logo.png" alt="Боловсролын мэдээллийн технологийн төв"><b>FineReport Agent</b></a>
<nav><a href="#how">Хэрхэн ажилладаг</a><a href="#rules">Хил хязгаар</a></nav><a class="btn pri" href="/app">Тайлангууд</a></div></header>
<main>
<section class="hero"><h1>Excel маягт өгнө. <span>Agent FineReport тайлан бэлдэнэ.</span></h1>
<p>Багана бүрийг DB-тэй тулгаж, SQL, dataset, .cpt template-ийг ноороглоно. Та шалгаж, батлахад л хангалттай.</p>
<div class="cta"><a class="btn pri" href="/app">Тайлан эхлүүлэх</a><a class="btn ghost" href="#how">Хэрхэн ажилладаг</a></div>
<div class="flow" aria-hidden="true"><i></i>{flow}</div></section>
<section class="say"><p>Нэг тайлан гараар 4.5 цаг: багана бүрийг хүснэгттэй тулгаж, нүд бүрийг нэг нэгээр холбоно. <span>Agent-ийн зорилго бол ~1 цаг.</span></p></section>
<section class="how" id="how"><div class="in"><h2>Маягтаас Designer хүртэл таван алхам</h2><ol>{steps}</ol></div></section>
<section class="rules" id="rules"><h2>Өгөгдөл байгууллагаас гарахгүй</h2><dl>{rules}</dl></section>
<section class="end"><div class="in"><div><h2>Дараагийн маягтаа оруулаад үз.</h2><p>Upload хийснээс хойш хэдхэн минутад mapping-ийн ноорог гарна.</p></div>
<a class="btn gold" href="/app">Тайлан эхлүүлэх</a></div></section></main>
<footer><div class="in"><img src="/static/itc-mark.png" alt=""><span>© Боловсролын мэдээллийн технологийн төв · Дотоод хэрэглээнд.</span></div></footer>
</body></html>""")


@app.get("/app")
def home(job: str = "", u: str = Depends(user)):
    j = UPLOADS.get(job)
    if j and j["status"] == "done" and len(j["slugs"]) == 1:
        return RedirectResponse(f"/p/{j['slugs'][0]}", 303)
    note = ""
    if j and j["error"]:
        note = f'<p class="note bad">«{e(j["name"])}» оруулж чадсангүй: {e(j["error"])}</p>'
    elif j and j["status"] == "done":
        note = f'<p class="note info">«{e(j["name"])}»-ээс {len(j["slugs"])} тайлан үүслээ. Sheet бүр сонгогдсон, Draft алхмаас эхэлнэ үү.</p>'
    elif j:
        note = f'<p class="note info">«{e(j["name"])}»: {e(j["status"])} Хуудас 5 секунд тутам шинэчлэгдэнэ.</p>'
    new = set(j["slugs"]) if j else set()
    def row(p):
        fresh = ' <span class="pill">Шинэ</span>' if p["slug"] in new else ""
        batch = f'<div class="hint" style="margin:2px 0 0">{e(p["batch"])}</div>' if p.get("batch") else ""
        status = '<span class="pill ok">Батлагдсан</span>' if p.get("approved") else '<span class="pill mute">Ноорог</span>'
        return (f'<tr><td><a href="/p/{e(p["slug"])}">{e(p["name"])}</a>{fresh}{batch}</td><td class="num">{e(p["created"])}</td>'
                f'<td class="mute">{e(p.get("created_by", ""))}</td><td>{status}</td></tr>')
    rows = "".join(row(p) for p in P.projects())
    auth = "" if USERS else '<span class="pill warn" title="FR_USERS тохируулаагүй — зөвхөн локал туршилтад">Нэвтрэлтгүй горим</span>'
    hint = "<b>Excel файл сонгох</b> · .xlsx, .numbers"
    return page("Тайлангууд", f"""<div class="head"><div><h1>Тайлангууд</h1>
<p>Excel маягт оруулж, mapping батлаад .cpt багцаа татна.</p></div>{auth}</div>{note}
<section><h2>Шинэ тайлан</h2>
<form method="post" action="/new" enctype="multipart/form-data" class="upload" onsubmit="this.querySelector('button').disabled=true">
<input name="name" placeholder="Нэр (заавал биш)" aria-label="Тайлан эсвэл багцын нэр">
<label class="drop">{I_UP}<input type="file" name="xlsx" accept=".xlsx,.numbers" required
onchange="this.nextElementSibling.innerHTML=this.files[0]?this.files[0].name:'{hint}';this.parentNode.classList.toggle('has',!!this.files[0])">
<span>{hint}</span></label><button>Тайлан үүсгэх</button></form>
<p class="hint">Олон sheet-тэй файл бол sheet бүр тусдаа тайлан болно. Excel-ийн зөвхөн бүтэц (толгой, merge, формат) Claude руу явна,
мөрийн утга явахгүй. App DB-д холбогдохгүй, SQL-ийг та ажиллуулна.</p></section>
<section><table class="list"><tr><th>Нэр</th><th>Үүсгэсэн</th><th>Хэн</th><th>Mapping</th></tr>
{rows or '<tr><td colspan=4 class=empty>Одоогоор тайлан алга. Дээрээс эхний маягтаа оруулна уу.</td></tr>'}</table></section>""",
                refresh=5 if j and j["status"] != "done" and not j["error"] else 0)


@app.post("/new")
async def new(name: str = Form(""), xlsx: UploadFile = File(...), u: str = Depends(user)):
    fn = xlsx.filename or ""
    if not fn.lower().endswith((".xlsx", ".numbers")):
        raise HTTPException(400, ".xlsx эсвэл .numbers файл оруулна уу")
    data, name = await xlsx.read(), name.strip() or fn.rsplit(".", 1)[0]
    jid = secrets.token_hex(4)
    UPLOADS[jid] = {"name": name, "status": "Файл уншиж байна…", "error": "", "slugs": []}

    def job():  # том файлыг sheet бүрээр хуваахад хэдэн минут болдог тул background-д
        try:
            UPLOADS[jid]["slugs"] = P.split_upload(name, fn, data, u, lambda s: UPLOADS[jid].update(status=s))
            UPLOADS[jid]["status"] = "done"
        except Exception as ex:  # noqa: BLE001 — UI-д харуулна
            UPLOADS[jid]["error"] = str(ex)
            traceback.print_exc()

    threading.Thread(target=job, daemon=True).start()
    return RedirectResponse(f"/app?job={jid}", 303)


@app.get("/p/{slug}")
def project(slug: str, tab: str = "mapping.md", u: str = Depends(user)):
    m = P.meta(slug)
    st = DRAFTS.get(slug, "")
    # 1. sheet
    opts = "".join(f'<option {"selected" if s == m["sheet"] else ""}>{e(s)}</option>' for s in P.sheets(slug))
    s1 = f"""<section><h2><span class="step">1</span>Excel sheet</h2>
<form method="post" action="/p/{slug}/sheet" class="row"><select name="sheet" aria-label="Sheet">{opts}</select><button class="sec">Сонгох</button>
{'<span class="pill ok">Сонгосон</span>' if m["sheet"] else '<span class="pill mute">Сонгоогүй</span>'}</form></section>"""
    # 2. draft
    has_files = any(P.read(slug, f).strip() for f in P.EDITABLE)
    if st == "running":
        s2 = '<p class="note info">Claude draft гаргаж байна, хэдэн минут болно. Хуудас 10 секунд тутам шинэчлэгдэнэ.</p>'
    else:
        err = f'<p class="note bad">{e(st)}</p>' if st.startswith("error") else ""
        dis = "" if m["sheet"] else "disabled"
        hint = "" if m["sheet"] else '<p class="note">Эхлээд 1-р алхамд sheet сонгоод «Сонгох» дарна уу.</p>'
        s2 = f"""{err}{hint}<form method="post" action="/p/{slug}/draft" class="row">
<input name="extra" style="flex:1;min-width:220px" placeholder="Нэмэлт тайлбар: шүүлтүүр, grain, эх хүснэгт…" aria-label="Нэмэлт тайлбар">
<button {dis}>{I_SPARK}Claude-оор draft гаргах</button></form>
<form method="post" action="/p/{slug}/example" class="row" style="margin-top:10px"><button class="sec" {dis}>Батлагдсан жишээгээр (ТМБ-5) эхлэх</button>
<span class="hint" style="margin:0">{'Одоогийн файлуудыг дарна, хуучин нь history/-д үлдэнэ.' if has_files else ''}</span></form>"""
    s2 = f'<section><h2><span class="step">2</span>Draft</h2>{s2}</section>'
    # 3. файлууд + батлах
    tabs = "".join(f'<a class="{"on" if f == tab else ""}" href="/p/{slug}?tab={f}">{f}</a>' for f in P.EDITABLE)
    tab = tab if tab in P.EDITABLE else "mapping.md"
    appr = (f'<span class="pill ok">Mapping баталсан · {e(m["approved"]["by"])} · {e(m["approved"]["at"])}</span>' if m.get("approved")
            else f'<form method="post" action="/p/{slug}/approve" class="row"><button {"" if P.read(slug, "mapping.json").strip() else "disabled"}>'
                 'Mapping-ийг батлах</button><span class="hint" style="margin:0">mapping.md, mapping.json-ийг уншиж, ❓ мөрүүдийг шийдсэний дараа</span></form>')
    s3 = f"""<section><h2><span class="step">3</span>Mapping ба SQL <small>засаад хадгална</small></h2><div class="tabs">{tabs}</div>
<p class="hint" style="margin:0 0 12px">{HELP[tab]}</p><form method="post" action="/p/{slug}/save/{tab}"><textarea name="text" placeholder="{e(HELP[tab])}">{e(P.read(slug, tab))}</textarea>
<div class="row" style="justify-content:space-between;margin-top:12px"><button class="sec">{tab} хадгалах</button></div></form>
<div style="border-top:1px solid var(--line);margin-top:16px;padding-top:16px">{appr}</div></section>"""
    # 4. шалгалт
    res = P.checks(slug) if has_files else []
    rows = "".join(f'<tr><td style="width:1%"><span class="pill {LEVEL[l][0]}">{LEVEL[l][1]}</span></td>'
                   f'<td style="width:1%"><code>{e(f)}</code></td><td>{e(t)}</td></tr>' for l, f, t in res)
    s4 = f'<section><h2><span class="step">4</span>Автомат шалгалт</h2><table>{rows or "<tr><td class=empty>SQL алга</td></tr>"}</table></section>'
    # 5. build
    ready = m.get("approved") and not any(l == "❌" for l, *_ in res)
    sopts = "".join(f"<option>{e(s)}</option>" for s in P.samples())
    zips = "".join(f'<a class="btn ghost" style="height:40px;font-size:14px" href="/p/{slug}/download/{z.name}">{I_DOWN}{e(z.name)}</a>'
                   for z in P.pdir(slug).glob("*.zip"))
    s5 = f"""<section><h2><span class="step">5</span>.cpt ба багц</h2>
<form method="post" action="/p/{slug}/build" class="row"><select name="sample" aria-label="Загвар .cpt">{sopts}</select>
<button {"" if ready else "disabled"}>Үүсгэх</button><span class="hint" style="margin:0">{"" if ready else "Mapping батлагдаж, алдаагүй болсны дараа идэвхжинэ."}</span></form>
<div class="row" style="margin-top:12px">{zips or '<span class="hint" style="margin:0">Багц алга</span>'}</div></section>"""
    logs = "".join(f"<li>{e(x)}</li>" for x in reversed(m["log"][-15:]))
    status = '<span class="pill ok">Батлагдсан</span>' if m.get("approved") else '<span class="pill mute">Ноорог</span>'
    head = (f'<a class="back" href="/app">{I_BACK}Тайлангууд</a><div class="head"><div><h1>{e(m["name"])}</h1>'
            f'<p>{e(m["sheet"] or "Sheet сонгоогүй")}</p></div>{status}</div>')
    return page(m["name"], f'{head}{s1}{s2}{s3}{s4}{s5}<section><h2>Түүх</h2><ul class="log">{logs}</ul></section>',
                refresh=st == "running")


@app.post("/p/{slug}/sheet")
def set_sheet(slug: str, sheet: str = Form(...), u: str = Depends(user)):
    P.make_layout(slug, sheet)
    P.log(slug, u, f"sheet: {sheet}")
    return RedirectResponse(f"/p/{slug}", 303)


@app.post("/p/{slug}/draft")
def start_draft(slug: str, extra: str = Form(""), u: str = Depends(user)):
    if DRAFTS.get(slug) == "running":
        return RedirectResponse(f"/p/{slug}", 303)
    DRAFTS[slug] = "running"

    def job():
        try:
            import llm
            out, used = llm.draft(P.structure(slug), extra)
            for key, fname in (("mapping_md", "mapping.md"), ("mapping_json", "mapping.json"),
                               ("views_sql", "views.sql"), ("dataset_sql", "dataset.sql")):
                P.write(slug, fname, out[key], f"{u} (Claude)")
            P.log(slug, u, f"Claude draft: {used}. Тэмдэглэл: {out['notes'][:500]}")
            DRAFTS[slug] = ""
        except Exception as ex:  # noqa: BLE001 — UI-д харуулна
            DRAFTS[slug] = f"error: {ex}"
            traceback.print_exc()

    threading.Thread(target=job, daemon=True).start()
    P.log(slug, u, "Claude draft эхэлсэн")
    return RedirectResponse(f"/p/{slug}", 303)


@app.post("/p/{slug}/example")
def from_example(slug: str, u: str = Depends(user)):
    ex = P.ROOT / "webapp" / "examples"
    for src, fname in (("mapping.md", "mapping.md"), ("mapping.json", "mapping.json"), ("dataset.sql", "dataset.sql")):
        P.write(slug, fname, (ex / src).read_text(encoding="utf-8"), u)
    return RedirectResponse(f"/p/{slug}", 303)


@app.post("/p/{slug}/save/{fname}")
def save(slug: str, fname: str, text: str = Form(""), u: str = Depends(user)):
    if fname not in P.EDITABLE:
        raise HTTPException(404)
    P.write(slug, fname, text.replace("\r\n", "\n"), u)
    return RedirectResponse(f"/p/{slug}?tab={fname}", 303)


@app.post("/p/{slug}/approve")
def approve(slug: str, u: str = Depends(user)):
    m = P.meta(slug)
    m["approved"] = {"by": u, "at": P.now()}
    m["log"].append(f"{P.now()} {u}: mapping баталсан")
    P.save_meta(slug, m)
    return RedirectResponse(f"/p/{slug}", 303)


@app.post("/p/{slug}/build")
def build(slug: str, sample: str = Form(...), u: str = Depends(user)):
    if sample not in P.samples():
        raise HTTPException(400, "sample алга")
    try:
        z = P.build(slug, sample, u)
    except (ValueError, RuntimeError) as ex:
        return page("Алдаа", f'<section><h2 class="bad">Багц үүссэнгүй</h2><pre>{e(str(ex))}</pre>'
                             f'<p><a href="/p/{slug}">← буцах</a></p></section>')
    return RedirectResponse(f"/p/{slug}/download/{z.name}", 303)


@app.get("/p/{slug}/download/{name}")
def download(slug: str, name: str, u: str = Depends(user)):
    f = P.pdir(slug) / name
    if f.suffix != ".zip" or f.parent != P.pdir(slug) or not f.exists():
        raise HTTPException(404)
    return FileResponse(f, filename=name)
