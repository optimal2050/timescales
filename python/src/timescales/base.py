"""The base grid and within-calendar aggregation (port of R/base-calendar.R)."""
from __future__ import annotations

import numpy as np
import pyarrow as pa

from ._dt import grid_us, instants_array
from ._utils import _check_calendar, _stop, _years
from .calendar_class import Calendar
from .members import _strs, nested_row_order
from .timeframes import calendar_units, merged_lengths, year_hours

_BASE_CACHE: dict[tuple, pa.Table] = {}


def base_calendar(years: object, by: object = "hour", tz: str = "UTC") -> pa.Table:
    """The datetime grid of whole Gregorian years: columns `datetime`, `year`.

    Each year runs [Jan 1 00:00, next Jan 1) local time in `tz`, in absolute
    steps of `by` ("hour", "15 min", "day", ...); `by="DSTday"` steps local
    days instead, keeping local midnight across a clock change. `years` is
    one year or several: integers, real numbers (truncated) or numeric
    strings. Cached.

    Examples
    --------
    >>> import timescales as ts
    >>> ts.base_calendar(2021).num_rows
    8760
    >>> ts.base_calendar([2020, 2021], by="day").num_rows
    731
    """
    ys = _years(years)
    if not ys:
        _stop("`years` must be one or more integers")
    key = (tuple(ys), str(by), tz)
    if key in _BASE_CACHE:
        return _BASE_CACHE[key]
    parts, yrs = [], []
    for y in ys:
        g = grid_us((y, 1, 1), (y + 1, 1, 1), by, tz)
        parts.append(g)
        yrs.append(np.full(g.shape, y, dtype=np.int32))
    us = np.concatenate(parts)
    out = pa.table({"datetime": instants_array(us, None, tz),
                    "year": pa.array(np.concatenate(yrs))})
    _BASE_CACHE[key] = out
    return out


def prune_calendar(x: Calendar, timeframe: str) -> Calendar:
    """Collapse to `timeframe` (or the single "ANNUAL" root); renamed
    `"name@TF"`.

    The members of `timeframe` become the leaf timeslices, each standing for
    the part of the year of its finer timeslices. Without a declared unit a
    merged timeslice is its own unit (width 1, weight 1); with one the share
    is the unit, the width one cycle of the finer timeslices in units and
    the weight what repeats it. A member whose finer timeslices are all left
    out keeps weight 0. A coarser timeframe stays when `timeframe` nests in
    it.
    """
    x = _check_calendar(x, "x")
    if not isinstance(timeframe, str):
        _stop("`timeframe` must be a single character string")
    lt, tfs, members, meta = x.leaftable, list(x.frames), x.members, x.meta
    base = meta.get("name") or ""
    total = lt["total"].to_pylist()
    if timeframe == "ANNUAL":
        tot = float(sum(total))
        root = pa.table({"ANNUAL": ["ANNUAL"], "share": [tot]})
        m = dict(meta)
        m["year_fraction"] = tot
        m.pop("units", None)
        m.pop("hour_blocks", None)
        m["name"] = base + "@ANNUAL" if base else "ANNUAL"
        if base:
            m["parent_name"] = base
        for k in ("tokens", "alignment", "member_labels"):
            m.pop(k, None)
        return Calendar(leaftable=root, timeframes=["ANNUAL"],
                        members={"ANNUAL": ["ANNUAL"]}, meta=m)
    if timeframe not in tfs:
        _stop("`timeframe` must be \"ANNUAL\" or one of the x's timeframes: %s",
              ", ".join(tfs))
    pos = tfs.index(timeframe)
    grp = _strs(lt, timeframe)
    first: dict[str, int] = {}
    for i, g in enumerate(grp):
        first.setdefault(g, i)
    # a coarser timeframe stays when each group has one member of it
    keep = []
    for tf in tfs[:pos + 1]:
        if tf != timeframe:
            seen: dict = {}
            col = _strs(lt, tf)
            if any(seen.setdefault(g, c) != c for g, c in zip(grp, col, strict=True)):
                continue
        keep.append(tf)
    share, width = lt["share"].to_pylist(), lt["width"].to_pylist()
    g_total: dict[str, float] = {}
    g_span: dict[str, float] = {}
    for g, t, s, w in zip(grp, total, share, width, strict=True):
        g_total[g] = g_total.get(g, 0.0) + t
        g_span[g] = g_span.get(g, 0.0) + s * w
    groups = list(first)
    units = calendar_units(meta, tfs)
    cols = {"share": share, "width": width,
            **{t: _strs(lt, t) for t in tfs}}
    length = merged_lengths([g_total[g] for g in groups], [g_span[g] for g in groups],
                            units.get(timeframe), year_hours(cols, tfs, units))
    rows = [first[g] for g in groups]
    agg = lt.select(keep).take(pa.array(rows, pa.int64()))
    for nm in ("share", "width", "weight"):
        agg = agg.append_column(nm, pa.array(length[nm], pa.float64()))
    agg = agg.take(pa.array(nested_row_order(agg, keep, members), pa.int64()))

    m = dict(meta)
    m["name"] = base + "@" + timeframe if base else timeframe
    if base:
        m["parent_name"] = base
    # timeslices left out take their part of the year with them
    yf = float(sum(total))
    if any(w <= 0 for w in length["weight"]):
        yf = max(yf, meta.get("year_fraction", 1))
    m["year_fraction"] = yf
    if meta.get("tokens") is not None:
        m["tokens"] = {k: v for k, v in meta["tokens"].items() if k in keep}
    if "HOUR" not in keep:
        m.pop("hour_blocks", None)
    for k in ("units", "alignment", "member_labels"):
        if meta.get(k) is not None:
            kept = {a: b for a, b in meta[k].items() if a in keep}
            if kept:
                m[k] = kept
            else:
                m.pop(k, None)
    return Calendar(leaftable=agg, timeframes=keep,
                    members={t: members[t] for t in keep}, meta=m)
