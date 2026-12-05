"""Navigation, queries and subsetting on a Calendar (port of R/navigate.R).

Everything works on members: each timeframe column of the leaftable holds
the member (node) of its row, relationships are read off the leaftable and
canonical order comes from `members`. A member is selected by name
(`timeslice=`) or by token label (`token=`).
"""
from __future__ import annotations

import hashlib
import sys
from collections.abc import Mapping, Sequence
from typing import Any

import nestedscales as ns
import pyarrow as pa

from ._utils import _calendar_name, _check_calendar, _check_timeframe, _preview, _stop
from .calendar_class import Calendar
from .members import (
    _strs,
    _upgrade_calendar,
    leaf_ids,
    select_members,
    token_vocab,
)
from .timeframes import calendar_units, year_hours

_FAMILY = pa.schema([("parent_timeframe", pa.string()), ("parent", pa.string()),
                     ("child_timeframe", pa.string()), ("child", pa.string())])


def calendar_timeframes(x: Calendar, finest: bool = False) -> list[str] | str:
    """Timeframes, coarsest first (or only the finest)."""
    x = _check_calendar(x, "x")
    return ns.scale_frames(x, finest=finest)


def calendar_rank(x: Calendar, timeframe: str | Sequence[str]) -> int | list[int]:
    """The rank of a timeframe in the hierarchy, 1 for the coarsest: one
    number for one timeframe, a list for several."""
    x = _check_calendar(x, "x")
    return ns.scale_rank(x, timeframe)


def calendar_timeslices(x: Calendar, timeframe: str | None = None) -> list[str]:
    """The leaf timeslices, or the members of one timeframe."""
    x = _check_calendar(x, "x")
    if timeframe is None:
        return leaf_ids(x)
    _check_leaf_timeframe(x, timeframe)
    return list(x.members[timeframe])


def calendar_leaftable(x: Calendar) -> pa.Table:
    """The leaftable: one row per leaf timeslice, a member column per
    timeframe, then `share`, `width`, `weight` and `total`."""
    x = _check_calendar(x, "x")
    return ns.scale_leaftable(x)


def _check_leaf_timeframe(cal: Calendar, timeframe: object,
                          arg: str = "timeframe") -> None:
    _check_timeframe(cal, timeframe, arg)
    tfs = [timeframe] if isinstance(timeframe, str) else list(timeframe)
    if not all(t in cal.frames for t in tfs):
        _stop("`%s` must be one of the calendar's timeframes; the ANNUAL root has "
              "no labels", arg)


def calendar_ancestry(x: Calendar) -> pa.Table:
    """Every (coarser, finer) member pair sharing a leaf timeslice."""
    x = _check_calendar(x, "x")
    out = ns.scale_ancestry(x)
    out = out.rename_columns(["parent_timeframe", "parent", "child_timeframe",
                              "child"])
    rows = sorted(zip(*(out[c].to_pylist() for c in out.column_names), strict=True))
    cols = list(zip(*rows, strict=True)) if rows else [(), (), (), ()]
    return pa.Table.from_arrays([pa.array(c, pa.string()) for c in cols],
                                schema=_FAMILY)


def calendar_family(x: Calendar, parent: str | None = None,
                    child: str | None = None) -> pa.Table:
    """Adjacent-timeframe parent/child member pairs, in leaftable order."""
    x = _check_calendar(x, "x")
    tfs = list(x.frames)
    pairs = list(zip(tfs[:-1], tfs[1:], strict=True))
    if len(tfs) >= 2 and parent is not None:
        _check_leaf_timeframe(x, parent, "parent")
        pairs = [p for p in pairs if p[0] == parent]
    if len(tfs) >= 2 and child is not None:
        _check_leaf_timeframe(x, child, "child")
        pairs = [p for p in pairs if p[1] == child]
    rows = []
    for a, b in pairs:
        for pa_, ch in dict.fromkeys(zip(_strs(x.leaftable, a),
                                         _strs(x.leaftable, b), strict=True)):
            rows.append((a, pa_, b, ch))
    cols = list(zip(*rows, strict=True)) if rows else [(), (), (), ()]
    return pa.Table.from_arrays([pa.array(c, pa.string()) for c in cols],
                                schema=_FAMILY)


def _related(cal: Calendar, timeframe: str, timeslice: Any, token: Any,
             target: str) -> list:
    _check_leaf_timeframe(cal, timeframe)
    _check_leaf_timeframe(cal, target, "target")
    sel = select_members(cal, timeframe, timeslice, token)
    return ns.scale_children(cal, timeframe, sel, target=target)


def _index(x: Calendar, timeframe: str) -> int:
    tfs = list(x.frames)
    if timeframe not in tfs:
        _check_leaf_timeframe(x, timeframe)
    return tfs.index(timeframe)


def calendar_children(x: Calendar, timeframe: str, timeslice: Any = None,
                      target: str | None = None, token: Any = None) -> list[str]:
    """Members one timeframe finer (or at `target`) within the selected
    members of `timeframe`: by name (`timeslice`) or token label (`token`)."""
    x = _check_calendar(x, "x")
    tfs = list(x.frames)
    i = _index(x, timeframe)
    if target is None:
        if i == len(tfs) - 1:
            _stop("'%s' is the finest timeframe; it has no children", timeframe)
        target = tfs[i + 1]
    return _related(x, timeframe, timeslice, token, target)


def calendar_parents(x: Calendar, timeframe: str, timeslice: Any = None,
                     target: str | None = None, token: Any = None) -> list[str]:
    """Members one timeframe coarser (or at `target`) containing the
    selected members of `timeframe`."""
    x = _check_calendar(x, "x")
    tfs = list(x.frames)
    i = _index(x, timeframe)
    if target is None:
        if i == 0:
            _stop("'%s' is the coarsest timeframe; it has no parents", timeframe)
        target = tfs[i - 1]
    return _related(x, timeframe, timeslice, token, target)


def _related_table(x: Calendar, timeframe: str, timeslice: Any, token: Any,
                   targets: Sequence[str]) -> pa.Table:
    tf_col, ts_col = [], []
    for t in targets:
        found = _related(x, timeframe, timeslice, token, t)
        tf_col += [t] * len(found)
        ts_col += found
    return pa.table({"timeframe": pa.array(tf_col, pa.string()),
                     "timeslice": pa.array(ts_col, pa.string())})


def calendar_descendants(x: Calendar, timeframe: str, timeslice: Any = None,
                         target: str | None = None, token: Any = None) -> pa.Table:
    """The members of every finer timeframe (down to `target`) within the
    selected members: columns `timeframe`, `timeslice`."""
    x = _check_calendar(x, "x")
    tfs = list(x.frames)
    i = _index(x, timeframe)
    j = len(tfs) - 1 if target is None else (
        tfs.index(target) if target in tfs else None)
    if j is None:
        _check_leaf_timeframe(x, target, "target")
    if j <= i:
        _stop("`target` must be finer than '%s'", timeframe)
    return _related_table(x, timeframe, timeslice, token, tfs[i + 1:j + 1])


def calendar_ancestors(x: Calendar, timeframe: str, timeslice: Any = None,
                       target: str | None = None, token: Any = None) -> pa.Table:
    """The members of every coarser timeframe (up to `target`) containing
    the selected members: columns `timeframe`, `timeslice`."""
    x = _check_calendar(x, "x")
    tfs = list(x.frames)
    i = _index(x, timeframe)
    j = 0 if target is None else (tfs.index(target) if target in tfs else None)
    if j is None:
        _check_leaf_timeframe(x, target, "target")
    if j >= i:
        _stop("`target` must be coarser than '%s'", timeframe)
    return _related_table(x, timeframe, timeslice, token, tfs[j:i])


def calendar_share(x: Calendar, timeframe: str,
                   within: str | None = None) -> pa.Table:
    """Each member's share of the year the calendar stands for, or of its
    `within` parent; one row per member. A timeslice left out (weight 0)
    has no share."""
    x = _check_calendar(x, "x")
    _check_leaf_timeframe(x, timeframe)
    if within is None:
        out = ns.scale_share(x, timeframe, weight="total")
        return out.select([timeframe, "share"])
    _check_leaf_timeframe(x, within, "within")
    tfs = list(x.frames)
    if tfs.index(within) >= tfs.index(timeframe):
        _stop("`within` ('%s') must be coarser than `timeframe` ('%s')",
              within, timeframe)
    out = ns.scale_share(x, timeframe, weight="total", within=within)
    rw = {v: i for i, v in enumerate(x.members[within])}
    rt = {v: i for i, v in enumerate(x.members[timeframe])}
    wi, ti = out[within].to_pylist(), out[timeframe].to_pylist()
    order = sorted(range(out.num_rows), key=lambda r: (rw[wi[r]], rt[ti[r]]))
    return out.take(pa.array(order, pa.int64())).select([within, timeframe, "share"])


def calendar_width(x: Calendar) -> pa.Table:
    """The length of every leaf timeslice in hours: the unit in hours
    (`unit_hours`), `width`, `weight` and their product `hours`."""
    x = _check_calendar(x, "x")
    lt, tfs = x.leaftable, list(x.frames)
    finest = tfs[-1]
    units = calendar_units(x.meta, tfs)
    cols = {c: lt[c].to_pylist() for c in ("share", "width", "weight", "total")}
    cols.update({t: _strs(lt, t) for t in tfs})
    yh = year_hours(cols, tfs, units)
    unit = ([units[finest]] * lt.num_rows if finest in units
            else [s * yh for s in cols["share"]])
    return pa.table({finest: pa.array(leaf_ids(x), pa.string()),
                     "unit_hours": pa.array(unit, pa.float64()),
                     "width": lt["width"], "weight": lt["weight"],
                     "hours": pa.array([t * yh for t in cols["total"]],
                                       pa.float64())})


def filter_calendar(x: Calendar, timeframe: str, timeslice: Any = None,
                    token: Any = None) -> Calendar:
    """Keep the leaf timeslices under the selected members of `timeframe`.

    `timeslice` takes members by name, `token` takes token labels and keeps
    every member carrying one of them. Lengths are not renormalised:
    `year_fraction` becomes the part of the year kept and the result is a
    sample of its root parent (`coverage`, `parent_totals`, `parent_name`,
    name `"parent[TF:codes]"`, coverage class `"sampled"`). The source is
    recorded in `meta["sampled_from"]` (see `calendar_source()`). A
    selection that keeps every leaf timeslice returns a calendar equal to
    `x`, as a new object.
    """
    x = _check_calendar(x, "x")
    _check_leaf_timeframe(x, timeframe)
    labels = select_members(x, timeframe, timeslice, token)
    want = set(labels)
    col = _strs(x.leaftable, timeframe)
    keep = [i for i, v in enumerate(col) if v in want]
    if not keep:
        _stop("no timeslices left after filtering '%s' to %s", timeframe,
              _preview(labels))
    if len(keep) == x.leaftable.num_rows:
        return ns.scale_set_props(x)
    lt = x.leaftable.take(pa.array(keep, pa.int64()))
    members = {}
    for tf in x.frames:
        seen = set(_strs(lt, tf))
        members[tf] = [v for v in x.members[tf] if v in seen]
    # a selection by token label is named by the labels, one by name by the
    # members
    if token is None:
        codes = list(dict.fromkeys(_strs(lt, timeframe)))
    else:
        tk = {str(v) for v in ([token] if isinstance(token, str) else token)}
        codes = [v for v in token_vocab(x, timeframe) if v in tk]
    if sum(len(c) for c in codes) + len(codes) <= 24:
        ident = "+".join(codes)
    else:  # R hashes with rlang::hash(), which is not reproducible here
        ident = "%d~%s" % (len(codes), hashlib.blake2b(
            "\n".join(sorted(codes)).encode(), digest_size=4).hexdigest())
    meta = _sample_meta(x, lt, "[%s:%s]" % (timeframe, ident))
    meta["year_fraction"] = float(sum(lt["total"].to_pylist()))
    return Calendar(leaftable=lt, timeframes=x.frames, members=members, meta=meta)


def _sample_meta(x: Calendar, kept: pa.Table, tag: str) -> dict:
    """Coverage of the ROOT parent, parent totals, the mangled name and the
    record of the source."""
    meta = dict(x.meta)
    totals = meta.get("parent_totals")
    if totals is None:
        totals = {"total": float(sum(x.leaftable["total"].to_pylist()))}
    cov = {"total": float(sum(kept["total"].to_pylist())) / totals["total"]}
    base = meta.get("parent_name") or meta.get("name") or ""
    # the source is the calendar the first subset was taken from
    if _source_record(x) is None and meta.get("coverage") is None:
        meta["sampled_from"] = _new_source_record(x)
    meta["parent_totals"] = dict(totals)
    meta["coverage"] = cov
    meta["parent_name"] = base
    meta["name"] = base + tag
    meta["coverage_class"] = "sampled"
    return meta


# The source of a subset ---------------------------------------------------------

# Catalog calendars as `calendar(id)` builds them, with their identity;
# emptied when a token is registered.
_CATALOG_BUILDS: dict[str, dict] = {}


def _catalog_calendar(name: object) -> dict | None:
    from .catalog import CALENDAR_CATALOG
    from .construct import calendar

    if not isinstance(name, str) or \
            (name[2:] if name.startswith("y_") else name) not in CALENDAR_CATALOG:
        return None
    hit = _CATALOG_BUILDS.get(name)
    if hit is not None:
        return hit
    try:
        cal = calendar(name)
    except ValueError:
        return None
    hit = {"calendar": cal, "id": ns.scale_id(cal)}
    _CATALOG_BUILDS[name] = hit
    return hit


def _same_calendar(x: Calendar, y: Calendar) -> bool:
    """Whether two calendars are the same in every part but `desc`."""
    if not (x.frames == y.frames and x.leaf == y.leaf and x.members == y.members
            and x.leaftable.equals(y.leaftable)
            and x.attributes.equals(y.attributes) and x.aliases.equals(y.aliases)
            and x.labels.equals(y.labels)):
        return False
    mx = {k: v for k, v in x.meta.items() if k != "desc"}
    my = {k: v for k, v in y.meta.items() if k != "desc"}
    return mx == my


def _new_source_record(x: Calendar) -> dict:
    """The record of `x` as a source: name and identity; the calendar
    itself only when the catalog does not reproduce it."""
    nm = _calendar_name(x, require=False)
    built = _catalog_calendar(nm)
    if built is not None and _same_calendar(x, built["calendar"]):
        return {"name": nm, "id": built["id"]}
    return {"name": nm, "id": ns.scale_id(x), "calendar": x}


def _source_record(calendar: Calendar) -> dict | None:
    meta = calendar.meta
    rec = meta.get("sampled_from")
    if rec is None and isinstance(meta.get("source"), Calendar):
        rec = meta["source"]
    if isinstance(rec, Calendar):
        rec = _upgrade_calendar(rec)
        return {"name": _calendar_name(rec, require=False), "id": ns.scale_id(rec),
                "calendar": rec}
    if not isinstance(rec, Mapping) or not isinstance(rec.get("name"), str):
        return None
    return dict(rec)


def _source_of(calendar: Calendar, quiet: bool = True) -> Calendar | None:
    rec = _source_record(calendar)
    if rec is None:
        return None
    if isinstance(rec.get("calendar"), Calendar):
        return _upgrade_calendar(rec["calendar"])
    # a record read from a definition file that had held its calendar: the
    # catalog does not reproduce that source, whatever it builds for the name
    lost = rec.get("rebuild") is False
    built = None if lost else _catalog_calendar(rec["name"])
    if built is None or built["id"] != rec.get("id"):
        if not quiet:
            print('the source "%s" (%s) %s, so it cannot be rebuilt' % (
                rec["name"], rec.get("id") or "",
                "was held as an object and did not travel in the definition file"
                if lost else "is not a calendar the catalog builds"),
                file=sys.stderr)
        return None
    return built["calendar"]


def calendar_source(calendar: Calendar, record: bool = False
                    ) -> Calendar | dict | None:
    """The calendar a subset was taken from, or None for a calendar that is
    not a subset.

    The source is rebuilt from the catalog and checked against the recorded
    identity, or is the calendar stored in the record. `record=True` returns
    the name and the identity alone (`{"name": ..., "id": ...}`).
    """
    calendar = _check_calendar(calendar)
    if record:
        rec = _source_record(calendar)
        if rec is None:
            return None
        return {"name": rec.get("name"), "id": rec.get("id")}
    return _source_of(calendar, quiet=False)


def calendar_coverage(x: Calendar,
                      weight: str | None = None) -> dict[str, float] | float:
    """The part of the year a calendar stands for, as a fraction of its
    parent: `{"total": ...}`, or the number when `weight` is given
    (`"total"`; `"share"` and `"weight"` give the same figure). Timeslices
    left out (weight 0) are not covered."""
    x = _check_calendar(x, "x")
    if weight is not None and weight not in ("total", "share", "weight"):
        _stop('unknown weight `%s`; use "total"', weight)
    meta = x.meta
    if meta.get("coverage") is None:
        cov = float(sum(x.leaftable["total"].to_pylist())) / (
            meta.get("year_fraction") or 1)
    else:
        cov = ns.scale_coverage(x, "total")
    return {"total": cov} if weight is None else cov


def calendar_next(x: Calendar, timeframe: str | None = None,
                  within: str | None = None, wrap: bool = True) -> pa.Table:
    """The member that follows each member of `timeframe` (default: the
    finest) in time: columns `timeslice`, `next_timeslice`.

    `within` keeps each chain inside a coarser timeframe; `wrap=False`
    leaves the last member of a chain without a successor instead of
    closing the chain into a cycle.
    """
    from .base import prune_calendar

    x = _check_calendar(x, "x")
    tfs = list(x.frames)
    if timeframe is None:
        timeframe = tfs[-1]
    _check_leaf_timeframe(x, timeframe)
    if within == "ANNUAL":
        within = None
    if within is not None:
        _check_leaf_timeframe(x, within, "within")
        if tfs.index(within) >= tfs.index(timeframe):
            _stop("`within` = '%s' must be COARSER than `timeframe` = "
                  "'%s'; it names the frame the chain stays inside.",
                  within, timeframe)
    lt = prune_calendar(x, timeframe).leaftable
    ids = _strs(lt, timeframe)
    n = len(ids)
    if within is None:
        grp: list = [0] * n
    else:
        if within not in lt.column_names:
            _stop("timeframe '%s' does not nest in `within` = '%s'", timeframe,
                  within)
        grp = _strs(lt, within)
    rows: dict = {}
    for i, g in enumerate(grp):
        rows.setdefault(g, []).append(i)
    nxt: list = [None] * n
    for idx in rows.values():
        for a, b in zip(idx[:-1], idx[1:], strict=True):
            nxt[a] = ids[b]
        if wrap:
            nxt[idx[-1]] = ids[idx[0]]
    return pa.table({"timeslice": pa.array(ids, pa.string()),
                     "next_timeslice": pa.array(nxt, pa.string())})
