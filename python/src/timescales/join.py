"""join_calendar() -- attach a calendar to a dataset (port of R/join.R).

Adds a timeslice column NAMED AFTER THE CALENDAR, so several calendars can
sit side by side; optional `<name>.<TF>` member columns, `<name>.token.<TF>`
token-label columns and the four length columns `<name>.share`, `.width`,
`.weight`, `.total`. Datetime-keyed data is labelled on the grid;
timeslice-keyed data is validated. Row order is kept.
"""
from __future__ import annotations

from collections.abc import Sequence
from typing import Any

import nestedscales as ns
import pyarrow as pa
import pyarrow.compute as pc
from nestedscales.backend import backend_scan

from ._dt import Fields, to_instants
from ._utils import _as_list, _calendar_name, _check_calendar, _preview, _stop, _warn
from .calendar_class import Calendar
from .expand import _years, expand_calendar
from .members import leaf_ids, token_labels, token_vocab
from .timeframes import LENGTH_COLS


def _factor(values: Sequence[str | None], levels: Sequence[str]) -> pa.Array:
    pos = {v: i for i, v in enumerate(levels)}
    return pa.DictionaryArray.from_arrays(
        pa.array([None if v is None else pos[v] for v in values], pa.int32()),
        pa.array(list(levels), pa.string()))


def join_calendar(data: Any, calendar: Calendar, key: str | None = None,
                  timeframes: bool | str | Sequence[str] | None = None,
                  meta: bool = False, as_factor: bool = True, year: Any = None,
                  by: object = None, tz: str = "UTC",
                  collect: bool | None = None, tokens: bool = False) -> Any:
    """Attach `calendar`'s leaf timeslices to `data`, keyed by a timeslice
    or datetime column.

    `timeframes` adds the member of each row at the named timeframes
    (`"<name>.<TF>"`), `tokens=True` their token labels
    (`"<name>.token.<TF>"`), and `meta=True` the lengths `"<name>.share"`,
    `".width"`, `".weight"` and `".total"`, the last being the part of the
    year the timeslice stands for.
    """
    calendar = _check_calendar(calendar)
    bk = ns.backend_of(data, "data")
    nm = _calendar_name(calendar)
    schema = ns.backend_schema(data, bk)
    lt, tfs = calendar.leaftable, list(calendar.frames)
    ids = leaf_ids(calendar)
    if key is None:
        for cand in (nm, "timeslice", "datetime"):
            if cand in schema.names:
                key = cand
                break
        else:
            _stop("`data` has no `%s`, `timeslice`, or `datetime` column; pass "
                  "`key=`", nm)
    if key not in schema.names:
        _stop("`data` has no column named `%s`; pass `key=`", key)
    kt = schema.field(key).type
    dtm_route = pa.types.is_timestamp(kt) or pa.types.is_date(kt)

    if timeframes is True:
        timeframes = tfs
    if timeframes is not None and timeframes is not False:
        timeframes = _as_list(timeframes)
        bad = [t for t in timeframes if t not in tfs]
        if bad:
            _stop("not timeframes of this calendar: %s", _preview(bad))
    else:
        timeframes = []
    new_cols = ([nm] if key != nm else []) + ["%s.%s" % (nm, t) for t in timeframes] \
        + (["%s.token.%s" % (nm, t) for t in timeframes] if tokens else []) \
        + (["%s.%s" % (nm, c) for c in LENGTH_COLS] if meta else [])
    clash = [c for c in new_cols if c in schema.names]
    if clash:
        _stop('attaching calendar "%s" would overwrite existing column(s): %s',
              nm, _preview(clash))
    if not new_cols:
        return data

    t = backend_scan(data, bk)
    leaf_ts = pa.array(ids, pa.string())
    if dtm_route:
        us, valid, _ = to_instants(t[key])
        if year is None:
            yy = Fields(us, valid, tz).year[valid]
            year = list(range(int(yy.min()) - 1, int(yy.max()) + 2))
        grid = expand_calendar(calendar, _years(year), by=by, tz=tz)
        g_us = pc.cast(pc.cast(grid["datetime"], pa.timestamp("us", tz=tz)),
                       pa.int64())
        pos = pc.index_in(pa.array(us, mask=~valid), value_set=g_us)
        label = grid["timeslice"].combine_chunks().take(pos)
    else:
        keys = pc.cast(t[key], pa.string())
        uniq = [k for k in pc.unique(keys).to_pylist() if k is not None]
        known = set(ids)
        if not any(k in known for k in uniq):
            _stop("no rows of `data` matched the calendar's timeslices; check `key=`")
        unknown = [k for k in uniq if k not in known]
        if unknown:
            _warn("%d code(s) in `x$%s` are not timeslices of the calendar: %s",
                  len(unknown), key, _preview(unknown))
        label = leaf_ts.take(pc.index_in(keys, value_set=leaf_ts))

    idx = pc.index_in(label, value_set=leaf_ts)
    out = t
    for tf in timeframes:
        col = lt[tf].combine_chunks()
        if as_factor:
            col = _factor(col.to_pylist(), calendar.members[tf])
        out = out.append_column("%s.%s" % (nm, tf), col.take(idx))
    if tokens:
        for tf in timeframes:
            lab = token_labels(calendar, tf)
            col = (_factor(lab, token_vocab(calendar, tf)) if as_factor
                   else pa.array(lab, pa.string()))
            out = out.append_column("%s.token.%s" % (nm, tf), col.take(idx))
    if meta:
        for c in LENGTH_COLS:
            out = out.append_column("%s.%s" % (nm, c), lt[c].combine_chunks().take(idx))
    if key != nm:
        out = out.append_column(nm, label)
    return ns.backend_restore(out, bk, collect)
