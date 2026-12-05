"""Calendar -- the time-dimension NestedScale (port of R/calendar-class.R).

A Calendar is a nested partition of a (model) year:

* `leaftable`  -- one row per leaf timeslice: a column per timeframe, each
  holding the member of its row at that timeframe, plus `share`, `width`,
  `weight` and the derived `total`; the finest timeframe is the leaf column
* `timeframes` -- the hierarchy, coarsest first
* `members`    -- the ordered members of each timeframe, the nodes of the
  hierarchy (`m01` at MONTH, `m01_h00` at HOUR)
* `meta`       -- `name`, `desc`, `year_start` ({month, day}),
  `utc_offset_minutes`, `year_fraction`, `tokens`, `alignment`, `units`
  (hours of one unit of a timeframe), and for a subset the sample
  bookkeeping and `sampled_from`, the record of its source

Three numbers state the length of a leaf timeslice. `share` is one unit of
its timeframe as a fraction of the year: one hour for a timeslice counted
in hours, the timeslice's own length for a month, a season, a day or a
week. `width` is its length in those units. `weight` is the number of times
it repeats; 0 leaves the timeslice out while the calendar keeps its row.
The part of the year a timeslice stands for is `share x width x weight`,
kept in `total`, which sums to `meta["year_fraction"]` over the timeslices
of positive weight.
"""
from __future__ import annotations

import math
from collections.abc import Mapping, Sequence
from dataclasses import dataclass
from typing import Any

import pyarrow as pa
import pyarrow.compute as pc
from nestedscales import (
    NestedScale,
    backend_pull,
    extend,
    scale_alias_property,
    scale_id,
    scale_vocab,
)

from ._utils import _stop
from .timeframes import LENGTH_COLS, calendar_units, length_errors, with_lengths

_RESERVED = ("slice", "timeslice", *LENGTH_COLS)


class _ReadOnlyDict(dict):
    """A mapping held inside `meta` (`year_start`, `tokens`, `units`, ...):
    a dict that refuses changes, so that a calendar shared between callers
    or kept in a cache cannot be altered through it. `dict(x)` is a plain
    copy."""

    __slots__ = ()

    def _refuse(self, *args: object, **kwargs: object) -> None:
        raise TypeError(
            "the metadata of a calendar is read-only; build a changed copy "
            "with Calendar(leaftable=x.leaftable, timeframes=x.timeframes, "
            "members=x.members, meta={**x.meta, ...})")

    __setitem__ = __delitem__ = __ior__ = _refuse  # type: ignore[assignment]
    clear = pop = popitem = setdefault = update = _refuse  # type: ignore[assignment]

    def copy(self) -> dict:
        return dict(self)

    def __reduce__(self) -> tuple:
        return (type(self), (dict(self),))


def freeze_meta(meta: Mapping) -> dict:
    """`meta` with every mapping nested in it made read-only (the engine
    protects the top level only). Other values are kept as they are."""
    def frozen(v: Any) -> Any:
        if isinstance(v, _ReadOnlyDict):
            return v
        if isinstance(v, dict):
            return _ReadOnlyDict({k: frozen(z) for k, z in v.items()})
        return v

    return {k: frozen(v) for k, v in meta.items()}


class Calendar(NestedScale):
    """A nested time partition of a model year; the leaf column is the
    finest timeframe.

    Built with `calendar()` from the catalog, `calendar_build()` from tokens
    or `calendar_from_leaftable()` from a table. `width` and `weight`
    default to 1 and `total` is computed.

    A calendar is a value: its fields cannot be assigned, `meta`, `members`
    and the mappings inside `meta` refuse changes, and every function
    returns a new object. Two calendars are equal when every field is
    equal; `hash(x)` is taken from `calendar_id(x)`, so equal calendars
    hash alike and a calendar can key a dict.

    `len(x)` is the number of leaf timeslices and `x[timeframe, timeslice]`
    is `filter_calendar(x, timeframe, timeslice)`. A calendar is not a
    container of its timeslices: iterating over it and `in` raise
    `TypeError`; `calendar_timeslices(x)` lists them.

    Examples
    --------
    >>> import timescales as ts
    >>> cal = ts.calendar("m12_h24")
    >>> cal
    <Calendar 'm12_h24' [MONTH/HOUR] leaf=288>
    >>> len(cal), cal.timeframes
    (288, ('MONTH', 'HOUR'))
    >>> cal["MONTH", "m01"]
    <Calendar 'm12_h24[MONTH:m01]' [MONTH/HOUR] leaf=24>
    """

    timeframes = scale_alias_property("frames")
    __iter__ = None
    __contains__ = None

    def __init__(self, leaftable: Any, timeframes: Sequence[str] | str,
                 members: Mapping[str, Sequence[str]], meta: Mapping | None = None,
                 *, attributes: Any = None, aliases: Any = None,
                 labels: Any = None) -> None:
        meta = dict(meta) if isinstance(meta, Mapping) else meta
        lt = leaftable if isinstance(leaftable, pa.Table) else backend_pull(leaftable)
        tfs = (timeframes,) if isinstance(timeframes, str) else tuple(timeframes)
        for t in tfs:
            if isinstance(t, str) and t in lt.column_names and \
                    not pa.types.is_string(lt.schema.field(t).type):
                lt = lt.set_column(lt.column_names.index(t), t,
                                   pc.cast(lt[t], pa.string()))
        lt = with_lengths(lt, tfs)
        # `total` is the one weight the shared engine works with; it is
        # declared only when it is there, finite and not negative, so that a
        # table it could not be computed for is reported by this validator
        if isinstance(meta, dict):
            ok = "total" in lt.column_names and _numeric_col(lt, "total") and all(
                z is not None and math.isfinite(z) and z >= 0
                for z in lt["total"].to_pylist())
            if ok:
                meta["weights"] = ("total",)
                meta["default_weight"] = "total"
            else:
                meta.pop("weights", None)
                meta.pop("default_weight", None)
            meta = freeze_meta(meta)
        leaf = tfs[-1] if tfs and isinstance(tfs[-1], str) else "timeslice"
        extend.scale_init(
            self, leaftable=lt, frames=tfs,
            members=dict(members) if isinstance(members, Mapping) else members,
            leaf=leaf, meta=meta, attributes=attributes, aliases=aliases,
            labels=labels)
        extend.scale_construct(self)

    def __repr__(self) -> str:
        name = self.meta.get("name") if isinstance(self.meta, Mapping) else None
        return "<Calendar %s[%s] leaf=%d>" % (
            "'%s' " % name if name else "", "/".join(self.frames),
            self.leaftable.num_rows)

    def __str__(self) -> str:
        return _format_calendar(self)

    def __hash__(self) -> int:
        return hash(scale_id(self))

    def __len__(self) -> int:
        return self.leaftable.num_rows

    def __getitem__(self, idx: tuple) -> Calendar:
        """`x[timeframe, timeslice]` is `filter_calendar(x, timeframe,
        timeslice)`."""
        from .navigate import filter_calendar

        if not isinstance(idx, tuple) or len(idx) != 2:
            _stop("subset a calendar as `x[timeframe, timeslice]`")
        return filter_calendar(self, idx[0], idx[1])


extend.set_scale_package(Calendar, "timescales")


@scale_vocab.register(Calendar)
def _(x: Calendar) -> dict[str, str]:
    return {"object": "Calendar", "frame": "timeframe", "frames": "timeframes",
            "member": "timeslice", "members": "timeslices",
            "leaves": "leaf timeslices",
            "register_rule": "register_calendar_rule()",
            "register_map": "register_calendar_map_between()"}


def _numeric_col(lt: pa.Table, c: str) -> bool:
    ty = lt.schema.field(c).type
    return pa.types.is_integer(ty) or pa.types.is_floating(ty)


def _validate_calendar(self: Calendar) -> list[str]:
    """R's Calendar validator, which S7 runs after the NestedScale one."""
    errs: list[str] = []
    lt, tfs, members, meta = self.leaftable, list(self.frames), self.members, self.meta
    cols = lt.column_names
    missing = [c for c in LENGTH_COLS if c not in cols]
    if missing:
        errs.append("`leaftable` missing columns: %s" % ", ".join(missing))
    if not tfs or not all(isinstance(t, str) and t != "" for t in tfs):
        errs.append("`timeframes` must be a non-empty character vector")
    elif len(set(tfs)) != len(tfs):
        errs.append("`timeframes` must be unique")
    elif any(t in _RESERVED for t in tfs):
        errs.append("`timeframes` must not use the reserved names slice, timeslice, "
                    "share, width, weight, total")
    else:
        miss = [t for t in tfs if t not in cols]
        if miss:
            errs.append("`leaftable` missing timeframe columns: %s" % ", ".join(miss))
        if self.leaf != tfs[-1]:
            errs.append("the leaf column must be the finest timeframe; a calendar in "
                        "the earlier layout (bare labels and a `timeslice` column) is "
                        "converted with upgrade_calendar()")
    if not isinstance(members, Mapping):
        errs.append("`members` must be a list")
    elif not errs:
        miss = [t for t in tfs if t not in members]
        if miss:
            errs.append("`members` missing entries for: %s" % ", ".join(miss))
        for t in [t for t in tfs if t in members]:
            lv = members[t]
            if (len(lv) == 0 or not all(isinstance(v, str) and v != "" for v in lv)
                    or len(set(lv)) != len(lv)):
                errs.append('`members[["%s"]]` must be a unique non-empty character '
                            "vector" % t)
                continue
            if set(lt[t].to_pylist()) != set(lv):
                errs.append('`members[["%s"]]` must contain exactly the values present '
                            "in `leaftable$%s`" % (t, t))
    for c in ("width", "weight"):
        if c in cols and not _numeric_col(lt, c):
            errs.append("`leaftable$%s` must be finite numeric values" % c)
    if "share" in cols:
        sh = lt["share"].to_pylist() if _numeric_col(lt, "share") else [None]
        if any(z is None or not math.isfinite(z) or z <= 0 for z in sh):
            errs.append("`leaftable$share` must be finite numeric values > 0")
    if not errs and isinstance(meta, Mapping):
        errs += length_errors(lt, tfs, meta)

    if not isinstance(meta, Mapping):
        errs.append("`meta` must be a list")
        return errs
    yf = meta.get("year_fraction", 1)
    if isinstance(yf, bool) or not isinstance(yf, (int, float)) or \
            not math.isfinite(yf) or yf <= 0:
        errs.append("`meta$year_fraction` must be a single finite numeric > 0")
    elif not errs:
        # the timeslices stand for `year_fraction` together; one left out
        # (weight 0) takes its part away
        tot = sum(lt["total"].to_pylist())
        if tot - yf > 1e-9 or (yf - tot > 1e-9 and all(
                w > 0 for w in lt["weight"].to_pylist())):
            errs.append("the timeslices stand for %g of the year together (the "
                        "sum of share x width x weight); it must equal "
                        "`meta$year_fraction` (%g)" % (tot, yf))
    cov = meta.get("coverage")
    if cov is not None:
        if not isinstance(cov, Mapping) or not all(
                k == "total" and isinstance(v, (int, float)) for k, v in cov.items()):
            errs.append('`meta$coverage` must be a numeric named "total"')
        elif any(not math.isfinite(v) or v <= 0 or v > 1 for v in cov.values()):
            errs.append("`meta$coverage` values must lie in (0, 1]")
        elif meta.get("parent_totals") is not None:
            pt = meta["parent_totals"]
            for w in [k for k in cov if k in pt]:
                if w not in cols or not _numeric_col(lt, w):
                    continue
                got = sum(z for z in lt[w].to_pylist() if z is not None) / pt[w]
                if abs(got - cov[w]) > 1e-8:
                    errs.append('`meta$coverage["%s"]` (%.6g) does not match the '
                                "leaftable (%.6g)" % (w, cov[w], got))
        pn = meta.get("parent_name")
        if pn is not None and not isinstance(pn, str):
            errs.append("`meta$parent_name` must be a single string")
    ys = meta.get("year_start")
    if ys is not None:
        if not isinstance(ys, Mapping) or ys.get("month") is None or \
                ys.get("day") is None:
            errs.append("`meta$year_start` must be `list(month = , day = )`")
        else:
            if not 1 <= int(ys["month"]) <= 12:
                errs.append("`meta$year_start$month` must be an integer in 1:12")
            if not 1 <= int(ys["day"]) <= 31:
                errs.append("`meta$year_start$day` must be an integer in 1:31")
    uom = meta.get("utc_offset_minutes")
    if uom is not None and (not isinstance(uom, (int, float)) or
                            not math.isfinite(uom) or abs(uom - round(uom)) > 1e-10):
        errs.append("`meta$utc_offset_minutes` must be a single integer (minutes)")
    return errs


extend.register_scale_validator(Calendar, _validate_calendar)


def _format_calendar(x: Calendar) -> str:
    from .members import _upgrade_calendar, meta_token
    from .navigate import _source_of, _source_record

    x = _upgrade_calendar(x)
    meta = x.meta
    out = ["Calendar: %s" % (meta.get("name") or "<unnamed>")]
    if meta.get("desc"):
        out.append("Description: %s" % meta["desc"])
    out.append("Timeframes (%d):" % len(x.frames))
    aln = meta.get("alignment") or {}
    units = calendar_units(meta, x.frames)
    for t in x.frames:
        tok = meta_token(x, t)
        extras = ([("token: " + tok)] if tok is not None else []) + \
            ([("alignment: " + aln[t])] if t in aln else []) + \
            (["unit: %g h" % units[t]] if t in units else [])
        out.append("  - %s (%d)%s" % (t, len(x.members[t]),
                                      " [%s]" % ", ".join(extras) if extras else ""))
    out.append("Leaf timeslices: %d" % x.leaftable.num_rows)
    out.append("year_fraction: %s" % _num(meta.get("year_fraction", 1)))
    rec = _source_record(x)
    if rec is not None:
        src = _source_of(x)
        out.append("Sampled from: %s%s" % (
            rec["name"], "" if src is None else
            " (%d leaf timeslices)" % src.leaftable.num_rows))
    ys = meta.get("year_start")
    if ys is not None:
        out.append("year_start: month=%d, day=%d" % (int(ys["month"]), int(ys["day"])))
    if meta.get("utc_offset_minutes") is not None:
        out.append("utc_offset_minutes: %s" % _num(meta["utc_offset_minutes"]))
    return "\n".join(out)


def _num(v: float) -> str:
    return str(int(v)) if float(v).is_integer() else "%.7g" % v


@dataclass(frozen=True)
class CalendarSummary:
    """The quantitative view of a calendar (R: `summary()` -> summary_Calendar)."""

    name: str
    desc: str
    timeframes: dict[str, int]
    tokens: dict[str, str] | None
    n_timeslices: int
    year_fraction: float
    coverage: dict[str, float]
    sampled: bool
    n_left_out: int
    parent_name: str | None
    coverage_class: str | None
    regularity: str | None
    share_range: tuple[float, float]
    width_range: tuple[float, float]
    weight_range: tuple[float, float]
    total_range: tuple[float, float]
    units: dict[str, float]
    year_start: dict | None
    utc_offset_minutes: int | None

    def __str__(self) -> str:
        # R's cat() separates its arguments by a space, also before ">"
        out = ["<summary of Calendar%s >" % (" '%s'" % self.name if self.name
                                         else "")]
        if self.desc:
            out.append("  desc:          %s" % self.desc)
        out.append("  timeframes:     " + " / ".join(
            "%s (%d)" % kv for kv in self.timeframes.items()))
        if self.tokens:
            out.append("  tokens:         " + ", ".join(
                "%s = %s" % kv for kv in self.tokens.items()))
        out.append("  timeslices:     %d" % self.n_timeslices)
        out.append("  year_fraction:  %.6g" % self.year_fraction)
        if self.sampled:
            out.append("  SAMPLED:        %.1f%% of the year%s" % (
                100 * next(iter(self.coverage.values())),
                " of '%s'" % self.parent_name if self.parent_name else ""))
        if self.n_left_out > 0:
            out.append("  left out:       %d of %d timeslices (weight 0)"
                       % (self.n_left_out, self.n_timeslices))
        if self.coverage_class == "sampled":
            out.append("  class:          sampled")
        elif self.coverage_class is not None:
            out.append("  catalog:        %s%s" % (
                self.coverage_class,
                ", " + self.regularity if self.regularity else ""))
        finest = list(self.timeframes)[-1]
        unit = self.units.get(finest)
        out.append("  share range:    %.4g .. %.4g" % self.share_range)
        out.append("  width range:    %.4g .. %.4g%s" % (
            *self.width_range, "" if unit is None else " (units of %g h)" % unit))
        out.append("  weight range:   %.4g .. %.4g" % self.weight_range)
        out.append("  total range:    %.4g .. %.4g" % self.total_range)
        if self.year_start is not None:
            out.append("  year_start:     month=%d, day=%d" % (
                int(self.year_start["month"]), int(self.year_start["day"])))
        if self.utc_offset_minutes is not None:
            out.append("  utc offset:     %s min" % _num(self.utc_offset_minutes))
        return "\n".join(out)


def calendar_summary(x: Calendar) -> CalendarSummary:
    """The coverage of a sample, the ranges of share, width, weight and
    total, the number of timeslices left out, the tokens and units, and the
    catalog classification."""
    from ._utils import _check_calendar
    from .navigate import calendar_coverage

    x = _check_calendar(x, "x")
    meta, lt = x.meta, x.leaftable
    cov = calendar_coverage(x)
    col = {c: lt[c].to_pylist() for c in LENGTH_COLS}

    def rng(c: str) -> tuple[float, float]:
        return (min(col[c]), max(col[c]))

    return CalendarSummary(
        name=meta.get("name") or "", desc=meta.get("desc") or "",
        timeframes={t: len(x.members[t]) for t in x.frames},
        tokens=dict(meta["tokens"]) if meta.get("tokens") else None,
        n_timeslices=lt.num_rows, year_fraction=meta.get("year_fraction", 1),
        coverage=cov, sampled=any(c < 1 for c in cov.values()),
        n_left_out=sum(1 for w in col["weight"] if w <= 0),
        parent_name=meta.get("parent_name"),
        coverage_class=meta.get("coverage_class"), regularity=meta.get("regularity"),
        share_range=rng("share"), width_range=rng("width"),
        weight_range=rng("weight"), total_range=rng("total"),
        units=calendar_units(meta, x.frames),
        year_start=meta.get("year_start"),
        utc_offset_minutes=meta.get("utc_offset_minutes"))
