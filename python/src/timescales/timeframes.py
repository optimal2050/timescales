"""Timeframe extraction from datetimes, and the lengths of a timeslice (port
of R/timeframes.R).

Fields follow lubridate's conventions: WDAY is Sunday-first unless
`week_start` is given, WEEK is `(yday - 1) %/% 7 + 1` (not ISO), WHOUR is
Monday-first.

A leaftable states the length of a timeslice by three numbers: `share` is
one unit of the timeslice's timeframe as a fraction of the year, `width` its
length in those units and `weight` the times it repeats (0 leaves it out).
`total = share x width x weight` is derived and is the weight the shared
engine works with.
"""
from __future__ import annotations

import math
import warnings
from collections.abc import Mapping, Sequence
from typing import Any, Literal

import numpy as np
import pyarrow as pa
import pyarrow.compute as pc

from ._dt import Fields, to_instants
from ._utils import (
    _as_list,
    _calendar_name,
    _check_calendar,
    _preview,
    _stop,
    _user_stacklevel,
)

CORE_TIMEFRAMES = ("YEAR", "QUARTER", "MONTH", "MDAY", "YDAY", "HOUR", "MINUTE",
                   "SECOND", "WDAY", "WHOUR", "MWEEK", "WEEK", "SEASON",
                   "DAYTYPE")

SEASON_LABELS = ("WIN", "SPR", "SUM", "FAL")
DAYTYPE_LABELS = ("WORKDAY", "WEEKEND")
#: The blocks of hours of the token `hp3`, in their order within a day.
#: "HOURTYPE" keys an HOUR timeframe whose labels are these blocks; it is
#: not a timeframe of its own.
HOUR_BLOCKS: dict[str, tuple[int, ...]] = {
    "DAY": tuple(range(6, 17)), "PEAK": tuple(range(17, 21)),
    "NIGHT": (21, 22, 23, 0, 1, 2, 3, 4, 5)}
HOURTYPE_LABELS = tuple(HOUR_BLOCKS)
#: The hours of the blocks as calendars built earlier held them.
HOUR_BLOCKS_EARLIER: dict[str, tuple[int, ...]] = {
    "DAY": (*range(6, 17), 21), "NIGHT": (22, 23, 0, 1, 2, 3, 4, 5),
    "PEAK": tuple(range(17, 21))}
_WDAY_SUNFIRST = ("SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT")
_WDAY_MONFIRST = ("MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN")
_SEASON_OF_MONTH = np.array([0, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4, 4, 1])

#: First integer of each timeframe's vocabulary; None = absolute, not ordinal.
TIMEFRAME_ORIGIN = {"YEAR": None, "QUARTER": 1, "MONTH": 1, "MDAY": 1, "YDAY": 1,
                    "HOUR": 0, "MINUTE": 0, "SECOND": 0, "WDAY": 1, "WHOUR": 0,
                    "MWEEK": 1, "WEEK": 1, "SEASON": 1, "DAYTYPE": 1,
                    "HOURTYPE": 1}


def _block_of_hour(blocks: Mapping[str, Sequence[int]] | None = None) -> list:
    of_hour: list = [None] * 24
    for nm, hours in (HOUR_BLOCKS if blocks is None else blocks).items():
        for h in hours:
            of_hour[int(h)] = nm
    return of_hour


def hour_block(h: Sequence[Any],
               blocks: Mapping[str, Sequence[int]] | None = None) -> list:
    """The block each hour of the day falls in (None outside 0-23)."""
    of_hour = _block_of_hour(blocks)
    out = []
    for z in h:
        if z is None or z != z or not 0 <= int(z) <= 23:
            out.append(None)
        else:
            out.append(of_hour[int(z)])
    return out


def is_hour_block(labels: Sequence[str | None]) -> bool:
    """Whether the labels are all blocks of hours (`DAY`, `PEAK`, `NIGHT`)."""
    labels = [v for v in labels if v is not None]
    return bool(labels) and all(v in HOURTYPE_LABELS for v in labels)


def tf_key(timeframe: str, labels: Sequence[str | None]) -> str:
    """The key of a timeframe in the extractor and formatter tables: an HOUR
    timeframe of blocks is keyed "HOURTYPE"."""
    if timeframe == "HOUR" and is_hour_block(labels):
        return "HOURTYPE"
    return timeframe


def calendar_block_hours(calendar: Any) -> dict[str, tuple[int, ...]]:
    """The hours of a calendar's blocks: its own (`meta["hour_blocks"]`) or
    the present ones."""
    own = calendar.meta.get("hour_blocks")
    if own is None:
        return HOUR_BLOCKS
    return {k: tuple(int(z) for z in _as_list(v)) for k, v in own.items()}


def calendar_hour_blocks(calendar: Any) -> bool:
    """Whether the calendar's timeslices of HOUR are blocks of hours."""
    from .members import token_labels

    return "HOUR" in calendar.frames and is_hour_block(
        token_labels(calendar, "HOUR"))


def extract(f: Fields, tf: str, week_start: int | None = None) -> np.ndarray:
    """The numeric value of a timeframe (float; NaN where the instant is NA)."""
    if tf == "YEAR":
        v = f.year
    elif tf == "QUARTER":
        v = (f.month - 1) // 3 + 1
    elif tf == "MONTH":
        v = f.month
    elif tf == "MDAY":
        v = f.mday
    elif tf == "YDAY":
        v = f.yday
    elif tf == "HOUR":
        v = f.hour
    elif tf == "MINUTE":
        v = f.minute
    elif tf == "SECOND":
        v = f.second + f.frac
    elif tf == "WDAY":
        v = f.wday(week_start)
    elif tf == "WEEK":
        v = (f.yday - 1) // 7 + 1
    elif tf == "WHOUR":
        v = (f.wday_mon - 1) * 24 + f.hour
    elif tf == "SEASON":
        v = _SEASON_OF_MONTH[f.month]
    elif tf == "DAYTYPE":
        v = np.where(f.wday_mon <= 5, 1, 2)
    elif tf == "HOURTYPE":
        pos = {nm: i + 1 for i, nm in enumerate(HOURTYPE_LABELS)}
        of_hour = np.array([pos[b] for b in _block_of_hour()])
        v = of_hour[f.hour]
    elif tf == "MWEEK":
        w = f.wday(week_start)
        w1 = (w - 1 - (f.mday - 1)) % 7 + 1
        v = (f.mday + w1 - 2) // 7 + 1
    else:
        _stop("Unsupported timeframe: '%s'. Must be one of: %s", tf,
              ", ".join(CORE_TIMEFRAMES))
    out = np.asarray(v, dtype=float)
    out[~f.valid] = np.nan
    return out


def _fmt(prefix: str, width: int) -> Any:
    return lambda x: [None if z is None else "%s%0*d" % (prefix, width, z) for z in x]


def _enum(labels: Sequence[str]) -> Any:
    return lambda x: [None if z is None or not 1 <= z <= len(labels)
                      else labels[z - 1] for z in x]


#: Canonical token formatters, numbers to labels.
TIMEFRAME_FORMATTERS = {
    "YEAR": _fmt("y", 4), "QUARTER": _fmt("Q", 1), "MONTH": _fmt("m", 2),
    "MDAY": _fmt("d", 2), "YDAY": _fmt("d", 3), "HOUR": _fmt("h", 2),
    "MINUTE": _fmt("min", 2), "SECOND": _fmt("sec", 2), "WDAY": _enum(_WDAY_SUNFIRST),
    "WHOUR": _fmt("h", 3), "SEASON": _enum(SEASON_LABELS),
    "DAYTYPE": _enum(DAYTYPE_LABELS), "HOURTYPE": _enum(HOURTYPE_LABELS),
    "MWEEK": _fmt("mw", 2), "WEEK": _fmt("w", 2)}


def _ints(v: np.ndarray) -> list:
    """Floats to Python ints (truncated like R's as.integer), NaN to None."""
    return [None if z != z else int(z) for z in v.tolist()]


def _deprecate_hourtype() -> None:
    warnings.warn(
        'as_timeframe(timeframe = "HOURTYPE") was deprecated in timescales 0.8.0. '
        "The hour types are timeslices of `HOUR`; the block of a datetime is "
        '`dtm2tsl(x, "hp3")`.', DeprecationWarning, stacklevel=_user_stacklevel())


def match_timeframe(timeframe: object, arg: str = "timeframe") -> str:
    if not isinstance(timeframe, str):
        _stop("`%s` must be a single character string", arg)
    tf = timeframe.upper()
    if tf == "HOURTYPE":
        _deprecate_hourtype()
        return tf
    if tf not in CORE_TIMEFRAMES:
        _stop('unsupported %s: "%s". Must be one of: %s', arg, timeframe,
              ", ".join(CORE_TIMEFRAMES))
    return tf


def _is_scalar(x: Any) -> bool:
    """A single value that is not a string: a datetime, a date, a numpy or
    pandas scalar."""
    return not isinstance(x, (str, bytes)) and not hasattr(x, "__iter__") and \
        not hasattr(x, "to_pylist")


def _is_numberlike(x: Any) -> bool:
    if isinstance(x, (int, float)) and not isinstance(x, bool):
        return True
    if isinstance(x, np.ndarray):
        return np.issubdtype(x.dtype, np.number)
    if _is_scalar(x):
        return False
    vals = [z for z in _as_list(x) if z is not None] if not isinstance(
        x, (str, bytes)) else [x]
    return bool(vals) and all(isinstance(z, (int, float)) and not isinstance(z, bool)
                              for z in vals)


def _is_stringlike(x: Any) -> bool:
    if isinstance(x, str):
        return True
    if isinstance(x, (pa.Array, pa.ChunkedArray)):
        t = x.type
        return pa.types.is_string(t) or pa.types.is_large_string(t) or \
            pa.types.is_dictionary(t)
    if _is_scalar(x):
        return False
    vals = [z for z in _as_list(x) if z is not None]
    return bool(vals) and all(isinstance(z, str) for z in vals)


def as_timeframe(x: Any, timeframe: str,
                 format: Literal["numeric", "token"] = "numeric", *,
                 calendar: Any = None, year: Any = None,
                 week_start: int | None = None) -> list:
    """Read one timeframe off datetimes, timeslices, or numbers.

    * datetimes: the field in the datetimes' time zone (`week_start=` for
      WDAY/MWEEK); a datetime without a time zone is read as UTC;
    * timeslices: read from `calendar=` (a Calendar or a name) by a join,
      never by parsing the text; `year=` for the weekday-derived timeframes;
    * numbers: `format="token"` spells them with the calendar's vocabulary
      (`calendar=`) or the canonical formatter; with a calendar of hour
      blocks an hour of the day gives the block it falls in.

    `"HOURTYPE"` still answers and is deprecated: the hour types are
    timeslices of `HOUR`.

    `calendar`, `year` and `week_start` are the only keywords: another one
    is a `TypeError`, not ignored.

    Examples
    --------
    >>> import datetime as dt
    >>> import timescales as ts
    >>> ts.as_timeframe([dt.datetime(2021, 3, 1, 5)], "MONTH")
    [3]
    >>> ts.as_timeframe([dt.datetime(2021, 3, 1, 5)], "HOUR", format="token")
    ['h05']
    """
    if format not in ("numeric", "token"):
        _stop("`format` should be one of: numeric, token")
    if _is_stringlike(x):
        from .timeslices import _as_timeframe_character

        return _as_timeframe_character(x, timeframe, format, calendar=calendar,
                                       year=year)
    if _is_numberlike(x):
        return _as_timeframe_numeric(x, timeframe, format, calendar)
    us, valid, tz = to_instants(x)
    tf = timeframe.upper()
    if tf == "HOURTYPE":
        _deprecate_hourtype()
    if tf not in (*CORE_TIMEFRAMES, "HOURTYPE"):
        _stop("Unsupported timeframe: '%s'. Must be one of: %s", tf,
              ", ".join(CORE_TIMEFRAMES))
    f = Fields(us, valid, tz)
    v = extract(f, tf, week_start)
    if format == "numeric":
        return [None if z != z else (z if tf == "SECOND" else int(z))
                for z in v.tolist()]
    if tf == "WDAY":
        # the label names the day; `week_start` changes only the numbering
        return [_WDAY_MONFIRST[int(z) - 1] if ok else None
                for z, ok in zip(f.wday_mon.tolist(), valid.tolist(), strict=True)]
    return TIMEFRAME_FORMATTERS[tf](_ints(v))


def timeframe_number(us: np.ndarray, valid: np.ndarray, tz: str, key: str) -> list:
    """The number of each instant at a timeframe key ("HOURTYPE" included)."""
    v = extract(Fields(us, valid, tz), key)
    return [None if z != z else (z if key == "SECOND" else int(z))
            for z in v.tolist()]


def _as_timeframe_numeric(x: Any, timeframe: str, format: str,
                          calendar: Any = None) -> list:
    tf = match_timeframe(timeframe)
    vals = [x] if isinstance(x, (int, float)) else _as_list(x)
    if format == "numeric":
        return vals
    if calendar is not None:
        from .timeslices import _as_calendar

        cal = _as_calendar(calendar)
        if tf == "HOUR" and calendar_hour_blocks(cal):
            return hour_block(vals, calendar_block_hours(cal))
        return value_vocab(vals, timeframe_vocab(cal, tf), tf)
    return TIMEFRAME_FORMATTERS[tf]([None if v is None or v != v else int(v)
                                     for v in vals])


def vocab_value(labels: Sequence[str | None], vocab: Sequence[str],
                timeframe: str) -> list:
    """Labels to numbers by position in a vocabulary."""
    origin = TIMEFRAME_ORIGIN[timeframe]
    if origin is None:
        _stop("%s values are absolute rather than ordinal, so a label carries no "
              "position in a vocabulary", timeframe)
    pos: dict = {}
    for i, v in enumerate(vocab):
        pos.setdefault(v, i)
    return [None if lab not in pos else pos[lab] + origin for lab in labels]


def timeframe_vocab(calendar: Any, timeframe: str) -> list[str]:
    """The token labels a calendar uses at a timeframe, in vocabulary order."""
    from .members import token_vocab

    calendar = _check_calendar(calendar, "calendar")
    if timeframe == "HOURTYPE" and calendar_hour_blocks(calendar):
        timeframe = "HOUR"
    if timeframe not in calendar.frames:
        _stop('calendar "%s" has no %s timeframe; it holds: %s',
              _calendar_name(calendar, require=False), timeframe,
              ", ".join(calendar.frames))
    return token_vocab(calendar, timeframe)


def value_vocab(values: Sequence[Any], vocab: Sequence[str],
                timeframe: str) -> list:
    """Numbers to labels by position in a vocabulary (out of range: None)."""
    origin = TIMEFRAME_ORIGIN[timeframe]
    if origin is None:
        _stop("%s values are absolute rather than ordinal, so they carry "
              "no position in a vocabulary", timeframe)
    out = []
    for v in values:
        if v is None or v != v:
            out.append(None)
            continue
        i = int(v) - origin
        out.append(vocab[i] if 0 <= i < len(vocab) else None)
    return out


# Share, width, weight ----------------------------------------------------------

#: Day counts of the year lengths a calendar of dated days can have.
YEAR_DAYS = tuple(range(360, 367))
#: The columns of the leaftable that state the length of a timeslice.
LENGTH_COLS = ("share", "width", "weight", "total")
#: Relative tolerance of the checks on `share` and `total`.
LENGTH_TOL = 1e-9
#: Hours of the period the members of a typological timeframe tile.
CYCLE_HOURS = {"YDAY": 24.0, "WEEK": 168.0}


def _r_round(x: float) -> float:
    """Round half to even, as R's `round()` does for whole numbers."""
    return float(round(x))


def share_year_days(share: Sequence[float] | None, day: bool = True) -> int | None:
    """The days of the year a constant share of one hour (or, with `day`,
    one day) implies; None when the shares differ or imply no such year."""
    if share is None or len(share) == 0 or any(
            z is None or z != z for z in share):
        return None
    lo, hi = min(share), max(share)
    if lo <= 0 or hi - lo > 1e-9 * hi:
        return None
    for per_day in ((24, 1) if day else (24,)):
        d = 1 / (per_day * lo)
        if abs(d - _r_round(d)) < 1e-6 and int(_r_round(d)) in YEAR_DAYS:
            return int(_r_round(d))
    return None


def _group_sums(values: Sequence[float], keys: Sequence[Any]) -> list[float]:
    """Sums by key, in the order the keys first appear (R: `rowsum(reorder =
    FALSE)`)."""
    agg: dict = {}
    for k, z in zip(keys, values, strict=True):
        agg[k] = agg.get(k, 0.0) + z
    return list(agg.values())


def member_spans(lt: Mapping[str, Sequence], timeframe: str,
                 finest: str) -> list[float]:
    """`share x width` of each leaf, or summed by member of `timeframe`."""
    width = lt.get("width")
    span = [s * (1.0 if width is None else width[i])
            for i, s in enumerate(lt["share"])]
    if timeframe == finest:
        return span
    return _group_sums(span, lt[timeframe])


def calendar_units(meta: Mapping, timeframes: Sequence[str]) -> dict[str, float]:
    """The declared units in hours by timeframe; HOUR is always one hour."""
    u = {k: float(v) for k, v in (meta.get("units") or {}).items()}
    if "HOUR" in timeframes and "HOUR" not in u:
        u["HOUR"] = 1.0
    return u


def year_hours(lt: Mapping[str, Sequence], timeframes: Sequence[str],
               units: Mapping[str, float] | None = None) -> float:
    """The hours of the year a leaftable is stated in (8760 unless the
    shares imply another year length)."""
    finest = timeframes[-1]
    u = (units or {}).get(finest)
    if u is not None:
        d = share_year_days([s / u for s in lt["share"]], day=False)
        if d is not None:
            return 24.0 * d
    for tf in reversed(timeframes):
        d = share_year_days(member_spans(lt, tf, finest))
        if d is not None:
            return 24.0 * d
    return 8760.0


def chain_year_hours(expansions: Sequence[Mapping[str, Sequence]]) -> float:
    """The hours of the year a chain of tokens implies."""
    n = 1
    for e in expansions:
        if max(e["share"]) - min(e["share"]) > 1e-12:
            break
        n *= len(e["label"])
        if n in YEAR_DAYS:
            return 24.0 * n
        if n % 24 == 0 and n // 24 in YEAR_DAYS:
            return float(n)
    return 8760.0


def _snap(v: float) -> float:
    return _r_round(v) if abs(v - _r_round(v)) < 1e-9 else v


def arrange_lengths(total: Sequence[float], year_hours: float,
                    unit: float | None = None, cycle: str | None = None,
                    piece: Sequence[float] | None = None) -> dict[str, list[float]]:
    """State parts of the year as share, width and weight.

    Without a unit or a cycle a timeslice is its own unit. With a cycle the
    length of a timeslice is its piece of one cycle; with a unit the share
    is the unit and the width counts it; the weight is what remains.
    """
    n = len(total)
    if unit is None and (cycle is None or piece is None):
        return {"share": [float(t) for t in total], "width": [1.0] * n,
                "weight": [1.0] * n}
    if cycle is not None and piece is not None:
        length = [p * CYCLE_HOURS[cycle] for p in piece]
    else:
        length = [float(unit)] * n
    if unit is None:
        share = [z / year_hours for z in length]
        width = [1.0] * n
    else:
        share = [unit / year_hours] * n
        width = [_snap(z / unit) for z in length]
    weight = [_snap(t / (s * w)) for t, s, w in zip(total, share, width, strict=True)]
    return {"share": share, "width": width, "weight": weight}


def arrange_under_hour(total: Sequence[float], hour: Sequence[str],
                       year_hours: float) -> dict[str, list[float]]:
    """Timeslices finer than single hours take the repetition of their hour."""
    per: dict = {}
    for h, t in zip(hour, total, strict=True):
        per[h] = per.get(h, 0.0) + t
    weight = [_snap(per[h] * year_hours) for h in hour]
    return {"share": [t / w for t, w in zip(total, weight, strict=True)],
            "width": [1.0] * len(total), "weight": weight}


def merged_lengths(total: Sequence[float], span: Sequence[float],
                   unit: float | None, year_hours: float) -> dict[str, list[float]]:
    """Share, width and weight of timeslices merged from finer ones.

    Without a unit a merged timeslice is its own unit; one whose finer
    timeslices are all left out keeps its span as the share, with weight 0.
    With a unit the share is the unit, the width the span in units and the
    weight what repeats the span.
    """
    n = len(total)
    if unit is None:
        return {"share": [t if t > 0 else s for t, s in zip(total, span, strict=True)],
                "width": [1.0] * n, "weight": [float(t > 0) for t in total]}
    share = [unit / year_hours] * n
    width = [s / sh for s, sh in zip(span, share, strict=True)]
    return {"share": share, "width": width,
            "weight": [t / (sh * w) for t, sh, w in zip(total, share, width,
                                                        strict=True)]}


def _is_numeric_col(t: pa.Table, col: str) -> bool:
    ty = t.schema.field(col).type
    return pa.types.is_integer(ty) or pa.types.is_floating(ty)


def with_lengths(lt: Any, timeframes: Sequence[str]) -> Any:
    """`width` and `weight` default to 1 and `total` is computed; the
    timeframe columns come first, then the four length columns."""
    if not isinstance(lt, pa.Table) or "share" not in lt.column_names or \
            not _is_numeric_col(lt, "share") or not timeframes or \
            not all(isinstance(t, str) and t in lt.column_names for t in timeframes):
        return lt
    # a timeframe named as a length column is reported by the validator
    if any(t in LENGTH_COLS for t in timeframes):
        return lt
    n = lt.num_rows
    for nm in ("width", "weight"):
        if nm not in lt.column_names:
            lt = lt.append_column(nm, pa.array([1.0] * n, pa.float64()))
        if not _is_numeric_col(lt, nm):
            return lt
    for nm in ("share", "width", "weight"):
        lt = lt.set_column(lt.column_names.index(nm), nm,
                           pc.cast(lt[nm], pa.float64()))
    total = pc.multiply(pc.multiply(lt["share"], lt["width"]), lt["weight"])
    if "total" in lt.column_names:
        lt = lt.drop_columns(["total"])
    lt = lt.append_column("total", total)
    rest = [c for c in lt.column_names if c not in (*timeframes, *LENGTH_COLS)]
    return lt.select([*timeframes, *LENGTH_COLS, *rest])


def _leaf_preview(lt: pa.Table, timeframes: Sequence[str],
                  hit: Sequence[bool]) -> str:
    ids = pc.cast(lt[timeframes[-1]], pa.string()).to_pylist()
    return _preview([i for i, h in zip(ids, hit, strict=True) if h])


def length_errors(lt: pa.Table, timeframes: Sequence[str], meta: Mapping) -> list[str]:
    """What is wrong with the lengths of a leaftable (the validator rules)."""
    errs: list[str] = []
    cols: dict[str, list] = {}
    for nm in ("width", "weight", "total"):
        if nm not in lt.column_names or not _is_numeric_col(lt, nm):
            return ["`leaftable$%s` must be finite numeric values" % nm]
        v = lt[nm].to_pylist()
        if any(z is None or not math.isfinite(z) for z in v):
            return ["`leaftable$%s` must be finite numeric values" % nm]
        cols[nm] = v
    share = lt["share"].to_pylist()
    bad = [w <= 0 for w in cols["width"]]
    if any(bad):
        errs.append("`leaftable$width` must be > 0 (timeframe units); not so for "
                    "timeslice(s): %s" % _leaf_preview(lt, timeframes, bad))
    bad = [w < 0 for w in cols["weight"]]
    if any(bad):
        errs.append("`leaftable$weight` must be >= 0 (0 leaves a timeslice out); "
                    "not so for timeslice(s): %s" % _leaf_preview(lt, timeframes, bad))
    if errs:
        return errs
    mass = [s * w * k for s, w, k in zip(share, cols["width"], cols["weight"],
                                        strict=True)]
    bad = [abs(t - m) > LENGTH_TOL * max(m, 1e-12)
           for t, m in zip(cols["total"], mass, strict=True)]
    if any(bad):
        errs.append("`leaftable$total` must equal share x width x weight; not so "
                    "for timeslice(s): %s" % _leaf_preview(lt, timeframes, bad))

    u = meta.get("units")
    if u is not None and len(u) > 0:
        ok = isinstance(u, Mapping) and all(
            isinstance(k, str) and k != "" and isinstance(v, (int, float))
            and not isinstance(v, bool) and math.isfinite(v) and v > 0
            for k, v in u.items())
        if not ok:
            return [*errs, "`meta$units` must be positive numbers (hours) "
                           "named by timeframe"]
        stray = [k for k in u if k not in timeframes]
        if stray:
            return [*errs, "`meta$units` names timeframes the calendar does not "
                           "hold: %s" % _preview(stray)]
    units = calendar_units(meta, timeframes)
    finest = timeframes[-1]
    if finest in units:
        unit = units[finest]
        if share_year_days([s / unit for s in share], day=False) is None:
            # the rows that are not the unit of the year the others agree on
            d = [unit / (24 * s) for s in share]
            good = [abs(z - _r_round(z)) < 1e-6 and int(_r_round(z)) in YEAR_DAYS
                    for z in d]
            if any(good):
                counts: dict[int, int] = {}
                for z, g in zip(d, good, strict=True):
                    if g:
                        counts[int(_r_round(z))] = counts.get(int(_r_round(z)), 0) + 1
                ref = min(k for k, c in counts.items() if c == max(counts.values()))
                good = [g and int(_r_round(z)) == ref
                        for z, g in zip(d, good, strict=True)]
            errs.append(
                "the share of a timeslice of timeframe `%s` must be one unit "
                "of it: %g hour(s) of the year (%g/8760 in a 365-day year); "
                "the hours a timeslice spans are its width and the times it "
                "repeats its weight. Not so for timeslice(s): %s"
                % (finest, unit, unit,
                   _leaf_preview(lt, timeframes, [not g for g in good])))
    if "HOUR" in timeframes and finest != "HOUR" and "HOUR" in lt.column_names:
        hour = pc.cast(lt["HOUR"], pa.string()).to_pylist()
        labs = [None if h is None else h.rsplit("_", 1)[-1] for h in hour]
        span = member_spans({"share": share, "width": cols["width"], "HOUR": hour},
                            "HOUR", finest)
        if not is_hour_block(labs) and share_year_days(span, day=False) is None:
            errs.append("the members of timeframe `HOUR` must each be one hour long "
                        "(share x width summed to 1/8760 of a 365-day year)")
    return errs
