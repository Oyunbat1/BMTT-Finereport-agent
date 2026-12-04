"""Read a report-format Excel and dump its layout to JSON.

Usage:
    python scripts/excel_to_spec.py input/report.xlsx [output/report/layout.json]

Output keeps only what matters for rebuilding the template in FineReport:
non-empty cells (value, formula, bold, fill, alignment, number format, borders),
merged ranges, column widths, row heights. The agent reads this JSON instead of
guessing from a screenshot.
"""
import json
import sys
from pathlib import Path

from openpyxl import load_workbook


def cell_info(c):
    info = {"ref": c.coordinate, "row": c.row, "col": c.column}
    v = c.value
    if isinstance(v, str) and v.startswith("="):
        info["formula"] = v
    elif v is not None:
        info["value"] = v if isinstance(v, (int, float, bool)) else str(v)
    if c.font is not None and c.font.bold:
        info["bold"] = True
    if c.fill is not None and c.fill.fgColor is not None and c.fill.fill_type:
        info["fill"] = c.fill.fgColor.rgb if isinstance(c.fill.fgColor.rgb, str) else None
    if c.alignment is not None:
        if c.alignment.horizontal:
            info["h_align"] = c.alignment.horizontal
        if c.alignment.wrap_text:
            info["wrap"] = True
    if c.number_format and c.number_format != "General":
        info["number_format"] = c.number_format
    sides = [s for s in ("left", "right", "top", "bottom") if getattr(getattr(c.border, s, None), "style", None)]
    if sides:
        info["border"] = sides
    return info


def sheet_spec(ws):
    cells = [cell_info(c) for row in ws.iter_rows() for c in row
             if c.value is not None]
    return {
        "name": ws.title,
        "dimensions": ws.dimensions,
        "merged": [str(r) for r in ws.merged_cells.ranges],
        "col_widths": {k: v.width for k, v in ws.column_dimensions.items() if v.width},
        "row_heights": {str(k): v.height for k, v in ws.row_dimensions.items() if v.height},
        "freeze_panes": ws.freeze_panes,
        "auto_filter": ws.auto_filter.ref,
        "cells": cells,
    }


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    src = Path(sys.argv[1])
    out = Path(sys.argv[2]) if len(sys.argv) > 2 else Path("output") / src.stem / "layout.json"
    wb = load_workbook(src)  # formulas kept as text, not evaluated
    spec = {"source": src.name, "sheets": [sheet_spec(ws) for ws in wb.worksheets]}
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(spec, ensure_ascii=False, indent=2), encoding="utf-8")
    n = sum(len(s["cells"]) for s in spec["sheets"])
    print(f"{out}  ({len(spec['sheets'])} sheet, {n} cell)")


if __name__ == "__main__":
    main()
