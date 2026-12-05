"""join_calendar() -- attach a calendar to a dataset (port of R/join.R).

Adds a timeslice column NAMED AFTER THE CALENDAR, so several calendars can
sit side by side; optional `<name>.<TF>` member columns, `<name>.token.<TF>`
token-label columns and the four length columns `<name>.share`, `.width`,
`.weight`, `.total`. Datetime-keyed data is labelled on the grid;
timeslice-keyed data is validated. Row order is kept, and the new columns
follow those of the data in a fixed order.
"""
from __future__ import annotations

from collections.abc import Sequence
from typing import Any

import nestedscales as ns
import pyarrow as pa
import pyarrow.compute as pc
from nestedscales.extend import backend_scan

from ._dt import to_instants
from ._utils import _as_list, _calendar_name, _check_calendar, _preview, _stop, _warn
from .calendar_class import Calendar
from .expand import datetime_grid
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

    The rows keep their order and the columns of `data` theirs. The new
    columns follow in a fixed order: the calendar column `"<name>"` (absent
    when `data` already has it and it is the key), the `"<name>.<TF>"`
    columns in the order of `timeframes`, the `"<name>.token.<TF>"` columns
    in the same order, then `"<name>.share"`, `".width"`, `".weight"` and
    `".total"`.

    A timeslice key is checked against the calendar: codes that are not
    its timeslices are warned about and get nulls, and it is an error when
    none matches. A datetime key is labelled on the grid of `year` (default:
    the years of the data, padded one year each side; missing datetimes
    take no part), in steps of `by` in the time zone `tz`. A datetime
    without a time zone is read as UTC. A table without rows returns no
    rows and the same columns.

    Examples
    --------
    >>> import pyarrow as pa
    >>> import timescales as ts
    >>> d = pa.table({"timeslice": ["m01", "m02"], "v": [1.0, 2.0]})
    >>> out = ts.join_calendar(d, ts.calendar("m12"), meta=True)
    >>> out.column_names
    ['timeslice', 'v', 'm12', 'm12.share', 'm12.width', 'm12.weight', 'm12.total']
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
    if not new_cols and dtm_route:
        return data

    t = backend_scan(data, bk)
    leaf_ts = pa.array(ids, pa.string())
    if dtm_route:
        us, valid, tz_x = to_instants(t[key])
        grid = datetime_grid(calendar, us, valid, tz_x, year, by, tz)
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
            _warn("%d code(s) in `data$%s` are not timeslices of the calendar: %s",
                  len(unknown), key, _preview(unknown))
        if not new_cols:
            return data
        label = leaf_ts.take(pc.index_in(keys, value_set=leaf_ts))

    idx = pc.index_in(label, value_set=leaf_ts)
    out = t
    if key != nm:
        out = out.append_column(nm, label)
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
    return ns.backend_restore(out, bk, collect)
