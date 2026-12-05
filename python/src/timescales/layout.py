"""calendar_layout() -- the segments of a calendar on a unit axis (port of
the data half of R/plot.R; the figures themselves stay in R).
"""
from __future__ import annotations

import pyarrow as pa

from ._utils import _check_calendar
from .calendar_class import Calendar
from .members import _strs, nested_row_order, token_labels
from .timeframes import calendar_units, merged_lengths, year_hours


def calendar_layout(x: Calendar, annual: bool = True) -> pa.Table:
    """One row per member of every timeframe, laid out left to right in
    chronological order.

    Columns: `timeframe`, `label` (the token label), `timeslice` (the
    member), `rank`, the segment `xmin`/`xmax` on a unit axis and its band
    `ymin`/`ymax`, the lengths `total`, `share`, `width`, `weight`, `order`
    (the first leaf row of the member) and `within` (its position inside its
    parent). A segment is as long as the part of the year it stands for; a
    timeslice left out (weight 0) keeps one cycle of its length so that the
    gap shows. `annual=True` adds the ANNUAL root as the first row.
    """
    x = _check_calendar(x, "x")
    tfs, meta = list(x.frames), x.meta
    yf = meta.get("year_fraction", 1)
    order = nested_row_order(x.leaftable, tfs, x.members)
    lt = x.leaftable.take(pa.array(order, pa.int64()))
    labs = {}
    for tf in tfs:
        by_row = token_labels(x, tf)
        labs[tf] = [by_row[i] for i in order]
    cols = {c: lt[c].to_pylist() for c in ("share", "width", "weight", "total")}
    codes = {tf: _strs(lt, tf) for tf in tfs}
    n = lt.num_rows
    units = calendar_units(meta, tfs)
    yh = year_hours({**cols, **codes}, tfs, units)
    span = [s * w for s, w in zip(cols["share"], cols["width"], strict=True)]
    kept = [w > 0 for w in cols["weight"]]
    ext = [t if k else s for t, k, s in zip(cols["total"], kept, span, strict=True)]
    denom = yf if all(kept) else sum(ext)
    w = [e / denom for e in ext]
    x1, acc = [], 0.0
    for z in w:
        acc += z
        x1.append(acc)
    x0 = [b - a for a, b in zip(w, x1, strict=True)]

    n_rows = len(tfs) + int(annual)
    rows: list[dict] = []
    if annual:
        tot = sum(cols["total"])
        rows.append({"timeframe": "ANNUAL", "label": "ANNUAL", "timeslice": "ANNUAL",
                     "rank": 0, "xmin": 0.0, "xmax": x1[-1],
                     "ymin": float(n_rows - 1), "ymax": n_rows - 1 + 0.9,
                     "total": tot, "share": max(tot, 0.0), "width": 1.0,
                     "weight": float(any(kept)), "order": 1, "within": 1})
    prev = [1] * n
    for i, tf in enumerate(tfs):
        # run-length groups of the path down to this timeframe
        gid, g = [], 0
        for r in range(n):
            if r == 0 or any(codes[t][r] != codes[t][r - 1] for t in tfs[:i + 1]):
                g += 1
            gid.append(g)
        starts = [r for r in range(n) if r == 0 or gid[r] != gid[r - 1]]
        ends = [*[s - 1 for s in starts[1:]], n - 1]
        tot = [sum(cols["total"][a:b + 1]) for a, b in zip(starts, ends, strict=True)]
        if i == len(tfs) - 1:
            length = {c: [cols[c][s] for s in starts]
                      for c in ("share", "width", "weight")}
        else:
            length = merged_lengths(
                tot, [sum(span[a:b + 1]) for a, b in zip(starts, ends, strict=True)],
                units.get(tf), yh)
        b = i + 1 + int(annual)
        seen: dict = {}
        for k, (s, e) in enumerate(zip(starts, ends, strict=True)):
            seen[prev[s]] = seen.get(prev[s], 0) + 1
            rows.append({"timeframe": tf, "label": labs[tf][s],
                         "timeslice": codes[tf][s], "rank": i + 1,
                         "xmin": x0[s], "xmax": x1[e],
                         "ymin": float(n_rows - b), "ymax": n_rows - b + 0.9,
                         "total": tot[k], "share": length["share"][k],
                         "width": length["width"][k], "weight": length["weight"][k],
                         "order": s + 1, "within": seen[prev[s]]})
        prev = gid
    schema = pa.schema([
        ("timeframe", pa.string()), ("label", pa.string()), ("timeslice", pa.string()),
        ("rank", pa.int32()), ("xmin", pa.float64()), ("xmax", pa.float64()),
        ("ymin", pa.float64()), ("ymax", pa.float64()), ("total", pa.float64()),
        ("share", pa.float64()), ("width", pa.float64()), ("weight", pa.float64()),
        ("order", pa.int32()), ("within", pa.int32())])
    return pa.Table.from_pylist(rows, schema=schema)
