"""Calendar constructors (ports of R/calendar-construct.R and
R/calendar-build.R).

* `calendar_from_leaftable()` -- any weighted leaf table with a hierarchy;
* `calendar_build("d365", "h24")` -- a Cartesian product of tokens;
* `calendar("d365_h24")` -- by catalog id or token string.
"""
from __future__ import annotations

from collections.abc import Mapping, Sequence
from typing import Any

import pyarrow as pa
import pyarrow.compute as pc
from nestedscales import backend_pull

from ._utils import _as_list, _stop
from .calendar_class import Calendar
from .catalog import CALENDAR_CATALOG, _calendar_m12_mday
from .members import _upgrade_calendar, nested_from_bare, nested_row_order
from .timeframes import arrange_lengths, arrange_under_hour, chain_year_hours
from .tokens import get_calendar_token, list_calendar_tokens, token_expand

_DEFAULT_YS = {"month": 1, "day": 1}


def _year_start(year_start: Any) -> dict:
    """`year_start` as `{"month": , "day": }`; None is January 1."""
    if year_start is None:
        return dict(_DEFAULT_YS)
    if not isinstance(year_start, Mapping) or year_start.get("month") is None \
            or year_start.get("day") is None:
        _stop('`year_start` must be a mapping with `month` and `day`, e.g. '
              '{"month": 4, "day": 1}')
    return dict(year_start)


def calendar_from_leaftable(leaftable: Any, timeframes: Sequence[str] | str,
                            members: Mapping[str, Sequence[str]] | None = None,
                            name: str = "", desc: str = "",
                            year_start: Mapping | None = None,
                            utc_offset_minutes: int = 0, year_fraction: float = 1,
                            row_order: str = "nested", layout: str = "auto",
                            units: Mapping[str, float] | None = None,
                            **meta: Any) -> Calendar:
    """Build a Calendar from a table with one row per leaf timeslice.

    The table has a column per timeframe and a numeric `share`, optionally
    `width` and `weight` (1 where absent); `total` is computed. With
    `layout="nested"` the timeframe columns hold members (`m01_h00`) and
    the finest one names the leaf timeslices. With `layout="bare"` they hold
    bare labels (`h00`), which are composed into members; a `timeslice`
    column, when present, names the leaves. `"auto"` reads a table with a
    `timeslice` column or a repeating finest column as bare labels.

    `units` declares the unit of a timeframe in hours (`{"HOUR": 1}`): the
    share of its timeslices is then that unit and `width` counts it.
    `members` gives the member (or, for bare labels, the label) order per
    timeframe; first appearance otherwise. Extra keyword arguments become
    meta entries.
    """
    row_order = _check_choice(row_order, ("nested", "given"), "row_order")
    layout = _check_choice(layout, ("auto", "nested", "bare"), "layout")
    year_start = _year_start(year_start)
    lt = leaftable if isinstance(leaftable, pa.Table) else backend_pull(leaftable)
    timeframes = _as_list(timeframes)
    if not timeframes or not all(isinstance(t, str) for t in timeframes):
        _stop("`timeframes` must be a non-empty character vector")
    missing = [t for t in timeframes if t not in lt.column_names]
    if missing:
        _stop("`leaftable` is missing timeframe columns: %s", ", ".join(missing))
    for t in timeframes:
        lt = lt.set_column(lt.column_names.index(t), t,
                           pc.cast(lt[t], pa.string()))
    if members is not None and not isinstance(members, Mapping):
        _stop("`members` must be a named list (one entry per timeframe)")

    finest = lt[timeframes[-1]].to_pylist()
    if layout == "auto":
        layout = "bare" if ("timeslice" in lt.column_names
                            or len(set(finest)) != len(finest)) else "nested"
    member_labels = None
    if layout == "bare":
        for t in [t for t in timeframes if t in (members or {})]:
            if {str(v) for v in members[t]} != set(lt[t].to_pylist()):
                _stop('`members[["%s"]]` must contain exactly the values present '
                      "in `leaftable$%s`", t, t)
        ids = None
        if "timeslice" in lt.column_names:
            ids = pc.cast(lt["timeslice"], pa.string()).to_pylist()
            if any(v is None for v in ids) or len(set(ids)) != len(ids):
                _stop("`leaftable$timeslice` must be unique and not missing")
        lt, members, member_labels = nested_from_bare(lt, timeframes, members,
                                                      leaf_ids=ids)
    elif "timeslice" in lt.column_names:
        _stop('`layout = "nested"` takes no `timeslice` column: the finest '
              "timeframe column names the leaf timeslices")
    if "share" not in lt.column_names:
        _stop("`leaftable` is missing required column `share`")

    if members is None:
        members = {t: list(dict.fromkeys(lt[t].to_pylist())) for t in timeframes}
    else:
        members = {k: list(v) for k, v in members.items()}
        for t in timeframes:
            if t not in members:
                members[t] = list(dict.fromkeys(lt[t].to_pylist()))
    if row_order == "nested":
        lt = lt.take(pa.array(nested_row_order(lt, timeframes, members), pa.int64()))
    if "leaves" in meta or "levels" in meta:
        _stop("arguments `leaves`/`levels` were renamed `leaftable`/`members` "
              "(2026-08 lattice); update the call")
    m: dict[str, Any] = {"name": str(name), "desc": str(desc),
                         "year_start": year_start,
                         "utc_offset_minutes": int(utc_offset_minutes),
                         "year_fraction": float(year_fraction)}
    for k, v in meta.items():  # R's modifyList(): NULL removes the entry
        if v is None:
            m.pop(k, None)
        else:
            m[k] = v
    if member_labels is not None:
        m["member_labels"] = member_labels
    if units:
        m["units"] = {k: float(v) for k, v in units.items()}
    return Calendar(leaftable=lt, timeframes=timeframes, members=members, meta=m)


def _check_choice(value: str, choices: Sequence[str], arg: str) -> str:
    if value not in choices:
        _stop("`%s` should be one of: %s", arg, ", ".join(choices))
    return value


def _nontrivial_year_start(ys: Mapping | None) -> bool:
    return ys is not None and not (int(ys["month"]) == 1 and int(ys["day"]) == 1)


def _rotate_fiscal(exp: dict, tf: str, year_start: Mapping) -> dict:
    n = len(exp["label"])
    if tf == "MONTH" and n == 12:
        start = int(year_start["month"])
    elif tf == "QUARTER" and n == 4:
        start = (int(year_start["month"]) - 1) // 3 + 1
    else:
        start = 1
    if start <= 1:
        return exp
    order = [*range(start - 1, n), *range(start - 1)]
    return {k: [v[i] for i in order] for k, v in exp.items()}


_CONSTRUCTION_ARGS = ("leaftable", "timeframes", "members", "name", "desc",
                      "year_start", "utc_offset_minutes", "year_fraction",
                      "row_order", "layout", "units", "tokens", "alignment")


def calendar_build(*tokens: str, name: str | None = None, desc: str = "",
                   year_start: Mapping | None = None, utc_offset_minutes: int = 0,
                   year_fraction: float = 1, **meta: Any) -> Calendar:
    """A calendar as the Cartesian product of tokens, coarsest first.

    A later token is nested in the earlier ones: the members of the second
    timeframe of `calendar_build("m12", "h24")` are `m01_h00` ... `m12_h23`.
    The part of the year of a leaf is `year_fraction` times the product of
    the token shares; it is stated as share, width and weight by the unit
    and the cycle of the finest token, so an hour of an average day is one
    hour with the days it stands for as its weight. The rows run in nested,
    chronological order. A nontrivial `year_start` rotates the
    MONTH/QUARTER member order.

    `year_start` is a mapping `{"month": , "day": }`. Keyword arguments
    other than the named ones become entries of `meta`.

    Examples
    --------
    >>> import timescales as ts
    >>> cal = ts.calendar_build("q4", "h24")
    >>> cal.timeframes, len(cal)
    (('QUARTER', 'HOUR'), 96)
    """
    if not tokens:
        _stop("`calendar_build()` requires at least one token name as a positional "
              "argument")
    if not all(isinstance(t, str) for t in tokens):
        _stop("Token arguments must be single character strings")
    defs = [get_calendar_token(t) for t in tokens]
    tfs = [d["timeframe"] for d in defs]
    dup = [t for i, t in enumerate(tfs) if t in tfs[:i]]
    if dup:
        _stop("Duplicate timeframes among tokens: %s", ", ".join(dup))
    bad = [k for k in meta if k in _CONSTRUCTION_ARGS]
    if bad:
        _stop("Named argument(s) %s collide with construction arguments; rename "
              "the meta entr%s", ", ".join("`%s`" % b for b in bad),
              "ies" if len(bad) > 1 else "y")
    year_start = _year_start(year_start)
    plain = [token_expand(t) for t in tokens]
    exps = plain
    if _nontrivial_year_start(year_start):
        exps = [_rotate_fiscal(e, tf, year_start)
                for e, tf in zip(plain, tfs, strict=True)]

    # expand.grid (the first factor varies fastest); calendar_from_leaftable()
    # then puts the rows in nested (chronological) order
    n_rows = 1
    for e in exps:
        n_rows *= len(e["label"])
    cols: dict[str, list] = {}
    total = [float(year_fraction)] * n_rows
    piece: list[float] = []
    rep = 1
    for e, tf in zip(exps, tfs, strict=True):
        k = len(e["label"])
        idx = [(r // rep) % k for r in range(n_rows)]
        cols[tf] = [e["label"][i] for i in idx]
        piece = [e["share"][i] for i in idx]
        total = [t * s for t, s in zip(total, piece, strict=True)]
        rep *= k
    # stated as share, width and weight by the unit and the cycle of the
    # finest token
    last = defs[-1]
    yh = chain_year_hours(plain)
    length = arrange_lengths(total, yh, unit=last.get("unit"),
                             cycle=last.get("cycle"), piece=piece)
    # timeslices finer than single hours take the repetition of their hour
    if "HOUR" in tfs and tfs.index("HOUR") < len(tfs) - 1 and \
            last.get("unit") is None and last.get("cycle") is None and \
            defs[tfs.index("HOUR")].get("cycle") is None:
        upto = tfs[:tfs.index("HOUR") + 1]
        hour = ["_".join(r) for r in zip(*(cols[t] for t in upto), strict=True)]
        length = arrange_under_hour(total, hour, yh)
    for nm in ("share", "width", "weight"):
        cols[nm] = length[nm]
    members = {tf: list(e["label"]) for e, tf in zip(exps, tfs, strict=True)}
    alignment = {tf: d["alignment"] for d, tf in zip(defs, tfs, strict=True)
                 if d.get("alignment") is not None}
    cycle = {tf: d["cycle"] for d, tf in zip(defs, tfs, strict=True)
             if d.get("cycle") is not None}
    units = {tf: d["unit"] for d, tf in zip(defs, tfs, strict=True)
             if d.get("unit") is not None}
    return calendar_from_leaftable(
        pa.table(cols), timeframes=tfs, members=members,
        name="_".join(tokens) if name is None else name, desc=desc,
        year_start=year_start, utc_offset_minutes=utc_offset_minutes,
        year_fraction=year_fraction, layout="bare", units=units,
        tokens=dict(zip(tfs, tokens, strict=True)),
        alignment=alignment or None, cycle=cycle or None, **meta)


def calendar(name: str, **kwargs: Any) -> Calendar:
    """A calendar by catalog id (`"m12_md365_h24"`) or token string
    (`"d365_h24"`); a `y_` prefix marks a year-qualified calendar.

    Keyword arguments go to `calendar_build()`: `desc`, `year_start`
    (`{"month": , "day": }`), `utc_offset_minutes` and `year_fraction` are
    its own, and any other keyword becomes an entry of `meta` under its
    name, as the `...` of the R function does. A misspelt keyword is
    therefore stored as metadata, not refused.

    Examples
    --------
    >>> import timescales as ts
    >>> cal = ts.calendar("d365_h24")
    >>> cal
    <Calendar 'd365_h24' [YDAY/HOUR] leaf=8760>
    >>> ts.calendar_timeslices(cal)[:2]
    ['d001_h00', 'd001_h01']
    >>> ts.calendar("m12", year_start={"month": 4, "day": 1}).members["MONTH"][0]
    'm04'
    """
    if not isinstance(name, str) or name == "":
        _stop("`name` must be a single non-empty character string")
    parsed = name[2:] if name.startswith("y_") else name
    entry = CALENDAR_CATALOG.get(parsed)
    if entry is not None:
        cal = _calendar_from_catalog(entry, name=name, **kwargs)
    else:
        toks = parsed.split("_")
        unknown = [t for t in dict.fromkeys(toks) if t not in list_calendar_tokens()]
        if unknown:
            _stop("Unknown token(s) in '%s': %s. Use list_calendar_tokens() to see "
                  "available tokens and calendar_catalog() for the named designs, "
                  "or register_calendar_token() to add custom tokens.",
                  name, ", ".join(unknown))
        cal = calendar_build(*toks, name=name, **kwargs)
    if name.startswith("y_"):
        cal = _with_meta(cal, year_qualified=True)
    return cal


def _with_meta(cal: Calendar, **changes: Any) -> Calendar:
    meta = dict(cal.meta)
    meta.update(changes)
    return Calendar(leaftable=cal.leaftable, timeframes=cal.frames,
                    members=cal.members, meta=meta, attributes=cal.attributes,
                    aliases=cal.aliases, labels=cal.labels)


def _calendar_from_catalog(entry: dict, name: str, **kwargs: Any) -> Calendar:
    for f in ("year_start", "utc_offset_minutes"):
        if entry.get(f) is not None and kwargs.get(f) is None:
            kwargs[f] = entry[f]
    if entry.get("month_lengths") is not None:
        cal = _calendar_m12_mday(entry["month_lengths"], "h24" in entry["tokens"],
                                 entry["tokens"], name=name, **kwargs)
    else:
        cal = calendar_build(*entry["tokens"], name=name, **kwargs)
    return _with_meta(cal, coverage_class=entry["coverage_class"],
                      regularity=entry["regularity"])


def as_calendar(x: Any) -> Calendar:
    """A Calendar from a NestedScale holding one (a scale reopened from a
    `nestedscales` store, which records no class). A scale stored in an
    earlier form is converted as `upgrade_calendar()` converts it."""
    import nestedscales as ns

    if not ns.scale_is(x):
        _stop("`x` must be a NestedScale or Calendar object")
    return _upgrade_calendar(x)
