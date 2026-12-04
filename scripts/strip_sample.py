"""Sample .cpt-ээс бодит өгөгдлийг (<TableDataMap>: EmbeddedTableData/RowData) хасаж, бүтэц, style-ийг үлдээнэ.
build_cpt.py нь TableDataMap-ийг бүхэлд нь сольдог тул цэвэрлэсэн sample-ээр ижил .cpt гарна.
Ажиллуулах: python3 scripts/strip_sample.py samples/<x>.cpt webapp/samples/<x>.cpt
"""
import re, sys
from pathlib import Path

src, dst = (Path(a) for a in sys.argv[1:3])
s = src.read_text(encoding="utf-8")
s = re.sub(r"<TableDataMap>.*?</TableDataMap>", "<TableDataMap>\n</TableDataMap>", s, flags=re.S)
assert "<RowData" not in s and "EmbeddedTableData" not in s, "өгөгдөл үлдсэн"
dst.parent.mkdir(parents=True, exist_ok=True)
dst.write_text(s, encoding="utf-8")
print(dst, f"{src.stat().st_size} → {dst.stat().st_size} байт")
