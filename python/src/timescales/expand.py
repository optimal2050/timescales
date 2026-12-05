"""Datetime -> timeslice, and the model-year grid (port of the first part of
R/recast.R)."""
from __future__ import annotations

from collections.abc import Mapping, Sequence
from typing import Any

import numpy as np
import pyarrow as pa
import pyarrow.compute as pc

from ._dt import (
    US,
    Fields,
    grid_us,
    instants_array,
    to_instants,
)
from ._utils import _check_calendar, _stop, _years
from .base import base_calendar
from .calendar_class import Calendar
from .construct import _nontrivial_year_start
from .members import has_token, leaf_ids, token_labels
from .rules import _match_arg
from .timeframes import (
    TIMEFRAME_FORMATTERS,
    calendar_block_hours,
    extract,
    hour_block,
    tf_key,
)
from .tokens import ALIGNMENT_RULES, valuation_vocab

_FULL_CARDINALITY = {"QUARTER": 4, "MONTH": 12, "HOUR": 24, "WHOUR": 168,
                     "MINUTE": 60, "SECOND": 60, "SEASON": 4, "DAYTYPE": 2,
                     "HOURTYPE": 3}
_ZERO_BASED = ("HOUR", "MINUTE", "SECOND", "WHOUR")
_WDAY_MONFIRST = ("MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN")


def _resolve_alignment(alignment: Any, meta_align: Mapping | None,
                       tf: str) -> str | None:
    if alignment is not None:
        if isinstance(alignment, str):
            return _match_arg(alignment, ALIGNMENT_RULES, "alignment")
        a = alignment.get(tf)
        if a is not None:
            return _match_arg(a, ALIGNMENT_RULES, "alignment")
    if meta_align:
        return meta_align.get(tf)
    return None


def _anchor_days(f: Fields, ys: Mapping) -> np.ndarray:
    """Days since the epoch of each instant's fiscal-year anchor."""
    m, d = int(ys["month"]), int(ys["day"])
    years = f.year
    uniq = np.unique(years)
    this = {int(y): np.datetime64("%04d-%02d-%02d" % (y, m, d)) for y in uniq}
    prev = {int(y): np.datetime64("%04d-%02d-%02d" % (y - 1, m, d)) for y in uniq}
    a = np.array([this[int(y)] for y in years], dtype="datetime64[D]")
    before = f.dates() < a
    if before.any():
        a[before] = np.array([prev[int(y)] for y in years[before]],
                             dtype="datetime64[D]")
    return a.astype(np.int64)


def _feb29_between(anchor_days: np.ndarray, days: np.ndarray) -> np.ndarray:
    """Feb 29s in [anchor, date)."""
    ya = anchor_days.astype("datetime64[D]").astype("datetime64[Y]").astype(
        np.int64) + 1970
    cnt = np.zeros(anchor_days.shape, dtype=np.int64)
    for off in (0, 1):
        yy = ya + off
        leap = ((yy % 4 == 0) & (yy % 100 != 0)) | (yy % 400 == 0)
        if not leap.any():
            continue
        cand = np.full(yy.shape, np.iinfo(np.int64).max, dtype=np.int64)
        cand[leap] = np.array(["%04d-02-29" % y for y in yy[leap]],
                              dtype="datetime64[D]").astype(np.int64)
        cnt += ((cand >= anchor_days) & (cand < days) & leap).astype(np.int64)
    return cnt


def _fmt(tf: str, vals: np.ndarray, ok: np.ndarray) -> np.ndarray:
    out = np.full(vals.shape, None, dtype=object)
    if ok.any():
        out[ok] = TIMEFRAME_FORMATTERS[tf]([int(z) for z in vals[ok]])
    return out


def _tf_labels(f: Fields, tf: str, vocab: Sequence[str], align: str | None,
               ys: Mapping | None,
               blocks: Mapping[str, Sequence[int]] | None = None) -> np.ndarray:
    n = f.valid.shape[0]
    if tf == "ANNUAL":
        return np.full(n, "ANNUAL", dtype=object)
    K = len(vocab)
    vset = set(vocab)
    # an HOUR timeframe of blocks takes the block the hour falls in, by the
    # hours of the calendar's blocks
    tf = tf_key(tf, vocab)
    if tf == "HOURTYPE":
        lab = hour_block([h if ok else None for h, ok in zip(
            f.hour.tolist(), f.valid.tolist(), strict=True)], blocks)
        return np.array([v if v in vset else None for v in lab], dtype=object)
    if tf in ("YDAY", "YEAR") and _nontrivial_year_start(ys):
        anchor = _anchor_days(f, ys)
        if tf == "YEAR":
            v = (anchor.astype("datetime64[D]").astype("datetime64[Y]")
                 .astype(np.int64) + 1970).astype(float)
        else:
            v = (f.days - anchor + 1).astype(float)
        v[~f.valid] = np.nan
    else:
        v = np.trunc(extract(f, tf))
    ok = ~np.isnan(v)

    if tf == "YEAR":
        tok = _fmt("YEAR", v, ok)
        return np.array([t if t in vset else None for t in tok], dtype=object)

    if tf == "YDAY" and align == "drop_feb29":
        is29 = f.valid & (f.month == 2) & (f.mday == 29)
        anchor = (_anchor_days(f, ys) if _nontrivial_year_start(ys) else
                  f.dates().astype("datetime64[Y]").astype("datetime64[D]")
                  .astype(np.int64))
        v = v - _feb29_between(anchor, f.days)
        v[is29] = np.nan
        ok = ~np.isnan(v)

    zero = tf in _ZERO_BASED
    ordv = v + 1 if zero else v.copy()
    over = ok & (ordv > K)
    if over.any():
        if align == "exact":
            _stop('alignment "exact": %d grid point(s) fall outside the %s '
                  "vocabulary (%d labels)", int(over.sum()), tf, K)
        elif align == "repeat_last":
            ordv[over] = K
        else:
            ordv[over] = np.nan
    ok_ord = ~np.isnan(ordv)
    v_fmt = ordv - 1 if zero else ordv

    if tf == "WDAY":
        tok = np.array([_WDAY_MONFIRST[int(z) - 1] if ok_ else None
                        for z, ok_ in zip(f.wday_mon.tolist(), f.valid.tolist(),
                                          strict=True)], dtype=object)
    else:
        tok = _fmt(tf, v_fmt, ok_ord)
    out = np.array([t if t is not None and t in vset else None for t in tok],
                   dtype=object)
    need = np.array([o is None for o in out], dtype=bool) & ok_ord
    if need.any() and _FULL_CARDINALITY.get(tf) == K:
        idx = ordv[need].astype(np.int64) - 1
        out[need] = np.array(vocab, dtype=object)[idx]
    return out


def _datetime_to_timeslice(us: np.ndarray, valid: np.ndarray, tz: str,
                           calendar: Calendar, alignment: Any = None) -> pa.Array:
    if us.shape[0] == 0:
        return pa.array([], pa.string())
    meta = calendar.meta
    # a timeframe that cross-cuts the chain is implied by the others and
    # takes no part in the match
    tfs = [tf for tf in calendar.frames if has_token(calendar, tf)]
    leaf_labs = {tf: token_labels(calendar, tf) for tf in tfs}
    offset = int(meta.get("utc_offset_minutes") or 0)
    f = Fields(us, valid, tz, shift_minutes=offset)
    labs = [_tf_labels(f, tf, valuation_vocab(calendar, tf, leaf_labs[tf]),
                       _resolve_alignment(alignment, meta.get("alignment"), tf),
                       meta.get("year_start"),
                       calendar_block_hours(calendar) if tf == "HOUR" else None)
            for tf in tfs]
    any_na = np.zeros(us.shape, dtype=bool)
    for lab in labs:
        any_na |= np.array([z is None for z in lab], dtype=bool)
    keys = ["".join(r) if not na else None
            for r, na in zip(zip(*labs, strict=True), any_na.tolist(), strict=True)]
    leaf_key = ["".join(r) for r in zip(*(leaf_labs[t] for t in tfs), strict=True)]
    first: dict = {}
    for i, k in enumerate(leaf_key):
        first.setdefault(k, i)
    ids = leaf_ids(calendar)
    return pa.array([None if k is None or k not in first else ids[first[k]]
                     for k in keys], pa.string())


def datetime_to_timeslice(dtm: Any, calendar: Calendar,
                          alignment: str | Mapping[str, str] | None = None) -> list:
    """The leaf timeslice each datetime falls in (None where none does).

    Datetimes are matched on the token labels of the calendar's members; a
    timeslice left out (weight 0) is still matched. In a calendar of hour
    blocks an hour falls in the block that holds it.

    A datetime without a time zone is read as UTC, and so is a date (its
    midnight). The fields of a pyarrow timestamp array with a time zone are
    read in that zone; aware Python datetimes are converted to UTC and read
    there. An empty input gives an empty list.

    The calendar's `utc_offset_minutes` shifts the instants first;
    `year_start` anchors YDAY and YEAR. `alignment` overrides how instants
    beyond a vocabulary map (one rule, or a mapping per timeframe).

    Examples
    --------
    >>> import datetime as dt
    >>> import timescales as ts
    >>> cal = ts.calendar("m12_h24")
    >>> ts.datetime_to_timeslice([dt.datetime(2021, 3, 1, 5),
    ...                           dt.datetime(2021, 7, 15, 23)], cal)
    ['m03_h05', 'm07_h23']
    """
    calendar = _check_calendar(calendar, "calendar")
    us, valid, tz = to_instants(dtm)
    return _datetime_to_timeslice(us, valid, tz, calendar, alignment).to_pylist()


def default_step(tfs: Sequence[str]) -> str:
    if "SECOND" in tfs:
        return "sec"
    if "MINUTE" in tfs:
        return "min"
    if "HOUR" in tfs or "WHOUR" in tfs:
        return "hour"
    return "day"


def _model_year_us(calendar: Calendar, year: int, by: object, tz: str) -> np.ndarray:
    meta = calendar.meta
    ys = meta.get("year_start") or {"month": 1, "day": 1}
    offset = int(meta.get("utc_offset_minutes") or 0)
    if not _nontrivial_year_start(ys) and offset == 0:
        g = base_calendar([year], by=by, tz=tz)["datetime"]
        return pc.cast(g, pa.int64()).to_numpy() * US
    m, d = int(ys["month"]), int(ys["day"])
    # the window is defined in calendar-local time; shift back to grid time
    return grid_us((year, m, d), (year + 1, m, d), by, tz) - offset * 60 * US


def _empty_grid(tz: str) -> pa.Table:
    return pa.table({"datetime": instants_array(np.zeros(0, np.int64), None, tz),
                     "year": pa.array([], pa.int32()),
                     "timeslice": pa.array([], pa.string())})


def datetime_grid(calendar: Calendar, us: np.ndarray, valid: np.ndarray,
                  data_tz: str, year: Any, by: object, tz: str) -> pa.Table:
    """The labelled grid a datetime-keyed table is joined to, as
    `expand_calendar()` returns it.

    With `year=None` the grid spans the years of the instants, read in
    their own zone and padded one year each side (the windows of
    `year_start` and `utc_offset_minutes` reach into the neighbouring
    Gregorian year); missing instants take no part. A table that holds no
    instant needs no grid point and gets a grid of zero rows.
    """
    if year is None:
        if not valid.any():
            return _empty_grid(tz)
        yy = Fields(us[valid], valid[valid], data_tz).year
        year = list(range(int(yy.min()) - 1, int(yy.max()) + 2))
    return expand_calendar(calendar, year, by=by, tz=tz)


def expand_calendar(x: Calendar, year: Any, by: object = None, tz: str = "UTC",
                    alignment: str | Mapping[str, str] | None = None) -> pa.Table:
    """The model year(s) as a datetime grid labelled with timeslices:
    columns `datetime`, `year`, `timeslice`.

    `year` is one year or several: integers, real numbers (truncated) or
    numeric strings. The grid runs in steps of `by` (default: the step of
    the finest timeframe) in the time zone `tz`; `by="DSTday"` steps local
    days, which are 23 or 25 hours long where the clock changes.
    """
    x = _check_calendar(x, "x")
    years = _years(year)
    if not years:
        _stop("`year` must be one or more integers")
    if by is None:
        by = default_step(x.frames)
    parts = []
    for y in years:
        us = _model_year_us(x, y, by, tz)
        valid = np.ones(us.shape, dtype=bool)
        parts.append(pa.table({
            "datetime": instants_array(us, None, tz),
            "year": pa.array(np.full(us.shape, y, dtype=np.int32)),
            "timeslice": _datetime_to_timeslice(us, valid, tz, x, alignment)}))
    return pa.concat_tables(parts)
