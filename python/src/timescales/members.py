"""Members of a timeframe, their token labels, earlier stored forms, and the
hooks of the shared engine (port of R/members.R and R/tree.R).

A member of a timeframe is a node of the hierarchy: `m01` at MONTH,
`m01_h00` at HOUR. Each timeframe column of the leaftable holds the node of
its row, so the finest column identifies the rows and is the leaf column.

A token label (`h00`, `d015`, `m01`) is the name a token gives a member
inside its parent. It is not stored: `token_labels()` reads it off the
member names, and everything that works with bare labels (datetime
matching, the numeric conversions) goes through it.
"""
from __future__ import annotations

from collections.abc import Mapping, Sequence
from pathlib import Path
from typing import Any

import nestedscales as ns
import pyarrow as pa
import pyarrow.compute as pc

from ._utils import _as_list, _preview, _stop
from .calendar_class import Calendar, freeze_meta
from .timeframes import (
    HOUR_BLOCKS_EARLIER,
    arrange_lengths,
    arrange_under_hour,
    calendar_units,
    is_hour_block,
    merged_lengths,
    share_year_days,
    with_lengths,
    year_hours,
)

_PER_FRAME_META = ("tokens", "alignment", "cycle", "member_labels", "units")
# top-level entries of `meta` the R binding holds as lists, not named vectors
_R_LIST_META = ("year_start", "alignment", "cycle", "sampled_from")


def _strs(lt: pa.Table, col: str) -> list:
    c = lt[col]
    if not pa.types.is_string(c.type):
        c = pc.cast(c, pa.string())
    return c.to_pylist()


def leaf_ids(calendar: Calendar) -> list[str]:
    """The leaf ids of a calendar, one per leaftable row."""
    return _strs(calendar.leaftable, calendar.frames[-1])


def meta_token(calendar: Any, timeframe: str) -> str | None:
    """The token a timeframe was built from, or None."""
    tk = calendar.meta.get("tokens")
    if not isinstance(tk, Mapping):
        return None
    return tk.get(timeframe)


def token_parent(calendar: Any, timeframe: str) -> str | None:
    """The nearest coarser timeframe `f` such that every member of
    `timeframe` is named `<member of f>_<label>`; None for the first
    timeframe of a chain and for one whose codes cross-cut the chain."""
    tfs = list(calendar.frames)
    if timeframe not in tfs or tfs.index(timeframe) == 0:
        return None
    lt = calendar.leaftable
    col = _strs(lt, timeframe)
    for f in reversed(tfs[:tfs.index(timeframe)]):
        if all(c is not None and p is not None and c.startswith(p + "_")
               for c, p in zip(col, _strs(lt, f), strict=True)):
            return f
    return None


def token_labels(calendar: Any, timeframe: str,
                 members: Sequence[str] | None = None) -> list:
    """The token label of every leaftable row at `timeframe`, or of the
    given `members` of it. Labels recorded in `meta["member_labels"]` win
    over the ones read off the names."""
    lt = calendar.leaftable
    col = _strs(lt, timeframe)
    parent = token_parent(calendar, timeframe)
    if parent is None:
        lab = list(col)
    else:
        lab = [c[len(p) + 1:] for c, p in zip(col, _strs(lt, parent), strict=True)]
    stored = (calendar.meta.get("member_labels") or {}).get(timeframe)
    if stored:
        lab = [stored.get(c, v) for c, v in zip(col, lab, strict=True)]
    if members is None:
        return lab
    first: dict = {}
    for c, v in zip(col, lab, strict=True):
        first.setdefault(c, v)
    return [first.get(m) for m in members]


def has_token(calendar: Any, timeframe: str) -> bool:
    """Whether a timeframe is part of the nested chain (False for a grouping
    whose codes cross-cut a coarser timeframe)."""
    tfs = list(calendar.frames)
    i = tfs.index(timeframe)
    if (i == 0 or token_parent(calendar, timeframe) is not None
            or (calendar.meta.get("member_labels") or {}).get(timeframe) is not None
            or meta_token(calendar, timeframe) is not None):
        return True
    lt = calendar.leaftable
    col = _strs(lt, timeframe)
    for f in tfs[:i]:
        seen: dict = {}
        for c, p in zip(col, _strs(lt, f), strict=True):
            if seen.setdefault(c, p) != p:
                return False
    return True


def token_vocab(calendar: Any, timeframe: str) -> list[str]:
    """The distinct token labels of `timeframe`, in the order of the
    registered token's vocabulary (rotated to the fiscal anchor) when one
    covers them, and of first appearance otherwise."""
    from .construct import _nontrivial_year_start, _rotate_fiscal
    from .tokens import _TOKEN_REGISTRY, infer_token, token_expand

    labs = list(dict.fromkeys(
        v for v in token_labels(calendar, timeframe, calendar.members[timeframe])
        if v is not None))
    tok = meta_token(calendar, timeframe)
    if tok is None or tok not in _TOKEN_REGISTRY:
        tok = infer_token(labs, timeframe)
    if tok is None:
        return labs
    full = token_expand(tok)
    ys = calendar.meta.get("year_start")
    if _nontrivial_year_start(ys):
        full = _rotate_fiscal(full, timeframe, ys)
    if not set(labs) <= set(full["label"]):
        return labs
    have = set(labs)
    return [v for v in full["label"] if v in have]


def select_members(calendar: Any, timeframe: str, timeslice: Any = None,
                   token: Any = None) -> list[str]:
    """The members of `timeframe` selected by name (`timeslice`) or by token
    label (`token`), in member order."""
    if timeslice is not None and token is not None:
        _stop("pass `timeslice` or `token`, not both")
    if timeslice is None and token is None:
        _stop("one of `timeslice` or `token` is required")
    members = list(calendar.members[timeframe])
    if token is not None:
        if not has_token(calendar, timeframe):
            _stop("timeframe '%s' has no token, so its members cannot be "
                  "selected with `token`; pass `timeslice`", timeframe)
        want = [str(v) for v in _as_list(token)]
        labs = token_labels(calendar, timeframe, members)
        unknown = [v for v in dict.fromkeys(want) if v not in set(labs)]
        if unknown:
            _stop("unknown token label(s) at timeframe '%s': %s", timeframe,
                  _preview(unknown))
        keep = set(want)
        return [m for m, v in zip(members, labs, strict=True) if v in keep]
    want = [str(v) for v in _as_list(timeslice)]
    known = set(members)
    unknown = [v for v in dict.fromkeys(want) if v not in known]
    if unknown:
        hint = ""
        labs = set(token_labels(calendar, timeframe, members))
        if all(v in labs for v in unknown):
            hint = "; these are token labels, pass them as `token`"
        _stop("unknown timeslice(s) at timeframe '%s': %s%s", timeframe,
              _preview(unknown), hint)
    keep = set(want)
    return [m for m in members if m in keep]


# From bare labels to nested members ---------------------------------------------


def nested_row_order(table: pa.Table, frames: Sequence[str],
                     members: Mapping[str, Sequence[str]]) -> list[int]:
    """Row order by each frame, coarsest first, in member order; codes that
    are not members last, ties in their given order."""
    keys = []
    for f in frames:
        pos = {m: i for i, m in enumerate(members[f])}
        last = len(pos)
        keys.append([pos.get(v, last) for v in _strs(table, f)])
    rows = list(zip(*keys, strict=True))
    return sorted(range(table.num_rows), key=rows.__getitem__)


def nested_from_bare(lt: pa.Table, timeframes: Sequence[str],
                     members: Mapping[str, Sequence[str]] | None = None,
                     leaf_ids: Sequence[str] | None = None
                     ) -> tuple[pa.Table, dict, dict | None]:
    """Compose nested members from a table of bare labels.

    The member of a row at a timeframe is the `_`-joined path of its labels
    down to that timeframe. `leaf_ids`, when given, name the finest members;
    where they differ from the composed path the bare labels of the finest
    timeframe are returned as member labels. Returns the leaftable (without
    a `timeslice` column), the members and the member labels (or None).
    """
    timeframes = list(timeframes)
    bare = {tf: _strs(lt, tf) for tf in timeframes}
    ids: dict[str, list] = {}
    prev: list | None = None
    for tf in timeframes:
        ids[tf] = list(bare[tf]) if prev is None else [
            "%s_%s" % (a, b) for a, b in zip(prev, bare[tf], strict=True)]
        prev = ids[tf]
    finest = timeframes[-1]
    member_labels = None
    if leaf_ids is not None:
        leaf_ids = [None if v is None else str(v) for v in leaf_ids]
        if leaf_ids != ids[finest]:
            ids[finest] = leaf_ids
            member_labels = {finest: dict(zip(leaf_ids, bare[finest], strict=True))}
    order_of = {tf: list((members or {}).get(tf) or dict.fromkeys(bare[tf]))
                for tf in timeframes}
    ord_ = nested_row_order(lt, timeframes, order_of)
    out = lt
    for tf in timeframes:
        out = out.set_column(out.column_names.index(tf), tf,
                             pa.array(ids[tf], pa.string()))
    if "timeslice" in out.column_names:
        out = out.drop_columns(["timeslice"])
    new_members = {tf: list(dict.fromkeys(ids[tf][r] for r in ord_))
                   for tf in timeframes}
    return out, new_members, member_labels


# Earlier stored forms -----------------------------------------------------------


def _is_old_layout(x: Any) -> bool:
    """The earlier layout: bare labels in the timeframe columns and a
    separate `timeslice` column identifying the rows."""
    return x.leaf == "timeslice" and (not x.frames or x.frames[-1] != "timeslice")


def _calendar_raw(x: Any) -> dict:
    tabs = {nm: getattr(x, nm) for nm in ("attributes", "aliases", "labels")
            if isinstance(getattr(x, nm, None), pa.Table)
            and getattr(x, nm).num_rows > 0}
    return {"lt": x.leaftable, "tfs": list(x.frames),
            "members": {k: list(v) for k, v in x.members.items()},
            "meta": dict(x.meta), "tabs": tabs}


def _calendar_from_raw(p: dict) -> Calendar:
    return Calendar(leaftable=p["lt"], timeframes=p["tfs"], members=p["members"],
                    meta=p["meta"], **p["tabs"])


def _needs_upgrade(x: Any) -> bool:
    lt = x.leaftable
    return (_is_old_layout(x)
            or any(f in ("DAYHOUR", "HOURTYPE") for f in x.frames)
            or (isinstance(lt, pa.Table) and "total" not in lt.column_names)
            or (x.meta or {}).get("coverage_class") == "representative")


def _upgrade_calendar(x: Any) -> Calendar:
    """`x` in the current form (itself when it already is).

    Four conversions, in this order, on the parts of the object: the earlier
    layout to nested members; the timeframes `DAYHOUR` and `HOURTYPE` to
    `HOUR`; a leaftable without `total` to share, width and weight; the
    coverage class `representative` to `averaged`.
    """
    if not _needs_upgrade(x):
        return x if isinstance(x, Calendar) else _calendar_from_raw(_calendar_raw(x))
    p = _calendar_raw(x)
    if _is_old_layout(x):
        p = _raw_nested(p)
    p = _raw_rename_frame(p, "DAYHOUR", "HOUR")
    p = _raw_rename_frame(p, "HOURTYPE", "HOUR")
    if "total" not in p["lt"].column_names:
        p = _raw_arrange(p)
    if p["meta"].get("coverage_class") == "representative":
        p["meta"]["coverage_class"] = "averaged"
    return _calendar_from_raw(p)


def _raw_rename_frame(p: dict, source: str, target: str) -> dict:
    """Rename a timeframe in the parts of a calendar: the leaftable column,
    the timeframe, the member list, the per-timeframe metadata and the
    `frame` column of the member tables."""
    if source not in p["tfs"] or target in p["tfs"]:
        return p

    def ren(v: Any) -> Any:
        return target if v == source else v

    p = dict(p)
    p["lt"] = p["lt"].rename_columns([ren(c) for c in p["lt"].column_names])
    p["tfs"] = [ren(t) for t in p["tfs"]]
    p["members"] = {ren(k): v for k, v in p["members"].items()}
    meta = dict(p["meta"])
    for nm in _PER_FRAME_META:
        if isinstance(meta.get(nm), Mapping):
            meta[nm] = {ren(k): v for k, v in meta[nm].items()}
    p["meta"] = meta
    tabs = {}
    for nm, tab in p["tabs"].items():
        if "frame" in tab.column_names:
            tab = tab.set_column(
                tab.column_names.index("frame"), "frame",
                pa.array([ren(v) for v in tab["frame"].to_pylist()], pa.string()))
        tabs[nm] = tab
    p["tabs"] = tabs
    return p


def _rekey_member_table(tab: pa.Table, bare: Mapping[str, list],
                        nested: Mapping[str, list]) -> pa.Table | None:
    """A row at `(frame, bare label)` becomes one row per member of `frame`
    carrying that label."""
    if tab is None or tab.num_rows == 0:
        return None
    if "unit" in tab.column_names and "member" not in tab.column_names:
        tab = tab.rename_columns(["member" if c == "unit" else c
                                  for c in tab.column_names])
    if "frame" not in tab.column_names or "member" not in tab.column_names:
        return None
    rows = []
    for r in tab.to_pylist():
        f = r["frame"]
        if f not in bare:
            continue
        hit = list(dict.fromkeys(n for b, n in zip(bare[f], nested[f], strict=True)
                                 if b == r["member"]))
        rows += [{**r, "member": h} for h in hit]
    if not rows:
        return None
    return pa.Table.from_pylist(rows, schema=tab.schema)


def _raw_nested(p: dict) -> dict:
    """The parts of a calendar of the earlier layout, with nested members."""
    p = dict(p)
    lt, tfs = p["lt"], p["tfs"]
    bare = {tf: _strs(lt, tf) for tf in tfs}
    ids = _strs(lt, "timeslice") if "timeslice" in lt.column_names else None
    new_lt, members, member_labels = nested_from_bare(lt, tfs, p["members"],
                                                      leaf_ids=ids)
    if member_labels is not None:
        p["meta"] = {**p["meta"], "member_labels": member_labels}
    nested = {tf: _strs(new_lt, tf) for tf in tfs}
    tabs = {}
    for nm, tab in p["tabs"].items():
        t = _rekey_member_table(tab, bare, nested)
        if t is not None:
            tabs[nm] = t
    p.update(lt=new_lt, members=members, tabs=tabs)
    return p


def _mass_year_hours(lt: pa.Table, tfs: Sequence[str],
                     mass: Sequence[float]) -> float:
    """The hours of the year, read from the part of the year of each member
    of a table of the earlier arrangement."""
    for tf in reversed(tfs):
        if tf == tfs[-1]:
            m = list(mass)
        else:
            agg: dict = {}
            for k, z in zip(_strs(lt, tf), mass, strict=True):
                agg[k] = agg.get(k, 0.0) + z
            m = list(agg.values())
        d = share_year_days(m)
        if d is not None:
            return 24.0 * d
    return 8760.0


def _last_label(ids: Sequence[str | None]) -> list:
    return [None if v is None else v.rsplit("_", 1)[-1] for v in ids]


def _raw_arrange(p: dict) -> dict:
    """The parts of a calendar of the earlier arrangement, in the present one.

    There `share` was the part of the year a timeslice stands for and
    `weight` that part in hours (0 for a timeslice left out); a stored
    `width` is not read. The part of the year is kept and stated anew by the
    unit and the cycle of the token of the finest timeframe, with one hour
    as the unit of `HOUR`. The coverage of a subset is re-keyed to `total`,
    and the units used are recorded.
    """
    from .tokens import _TOKEN_REGISTRY, get_calendar_token, token_expand

    p = dict(p)
    lt, tfs, meta = p["lt"], p["tfs"], dict(p["meta"])
    finest = tfs[-1]
    n = lt.num_rows
    mass = [float(z) for z in lt["share"].to_pylist()]
    left_out = [False] * n
    if "weight" in lt.column_names and (
            pa.types.is_floating(lt.schema.field("weight").type)
            or pa.types.is_integer(lt.schema.field("weight").type)):
        left_out = [z is not None and z <= 0 for z in lt["weight"].to_pylist()]

    ids = _strs(lt, finest)
    tok = meta_token(_MetaOnly(meta), finest)
    if tok is not None and tok in _TOKEN_REGISTRY:
        tdef: dict = get_calendar_token(tok)
        expansion = token_expand(tok)
    elif finest == "HOUR" and is_hour_block(_last_label(ids)):
        # blocks of hours without a recorded token are those of `hp3`
        tdef = get_calendar_token("hp3")
        expansion = token_expand("hp3")
    else:
        tdef, expansion = {}, None
    units = {k: float(v) for k, v in (meta.get("units") or {}).items()}
    unit = units.get(finest, tdef.get("unit"))
    if finest == "HOUR":
        unit = 1.0
    cycle = tdef.get("cycle")
    piece: list | None = None
    if cycle is not None:
        lab = _last_label(ids)
        stored = (meta.get("member_labels") or {}).get(finest)
        if stored:
            lab = [stored.get(i, v) for i, v in zip(ids, lab, strict=True)]
        share_of = dict(zip(expansion["label"], expansion["share"], strict=True))
        piece = [share_of.get(v) for v in lab]
        if finest == "HOUR" and is_hour_block(lab):
            # blocks keep the hours they were stored with: the part of its
            # parent each block stands for
            coarser = [_strs(lt, tf) for tf in tfs[:-1]]
            parent = list(zip(*coarser, strict=True)) if coarser else [()] * n
            tot: dict = {}
            for k, z in zip(parent, mass, strict=True):
                tot[k] = tot.get(k, 0.0) + z
            piece = [z / tot[k] for k, z in zip(parent, mass, strict=True)]
            if meta.get("hour_blocks") is None:
                meta["hour_blocks"] = dict(HOUR_BLOCKS_EARLIER)
        if any(z is None for z in piece):
            cycle = piece = None
            if finest != "HOUR":
                unit = None
    yh = _mass_year_hours(lt, tfs, mass)
    length = arrange_lengths(mass, yh, unit=unit, cycle=cycle, piece=piece)
    # timeslices finer than single hours take the repetition of their hour
    if ("HOUR" in tfs and finest != "HOUR" and unit is None and cycle is None
            and not is_hour_block(_last_label(_strs(lt, "HOUR")))):
        length = arrange_under_hour(mass, _strs(lt, "HOUR"), yh)
    weight = [0.0 if out else w
              for w, out in zip(length["weight"], left_out, strict=True)]
    for nm, v in (("share", length["share"]), ("width", length["width"]),
                  ("weight", weight)):
        arr = pa.array(v, pa.float64())
        lt = (lt.set_column(lt.column_names.index(nm), nm, arr)
              if nm in lt.column_names else lt.append_column(nm, arr))
    lt = with_lengths(lt, tfs)

    if unit is not None:
        units[finest] = float(unit)
    if "HOUR" in tfs:
        units["HOUR"] = 1.0
    if units:
        meta["units"] = units

    cov, pt = meta.get("coverage"), meta.get("parent_totals")
    if isinstance(cov, Mapping) and "total" not in cov:
        if isinstance(pt, Mapping) and "share" in pt:
            meta["parent_totals"] = {"total": float(pt["share"])}
            meta["coverage"] = {
                "total": sum(lt["total"].to_pylist()) / float(pt["share"])}
        else:
            meta["coverage"] = {"total": float(next(iter(cov.values())))}
            meta.pop("parent_totals", None)
    p.update(lt=lt, meta=meta)
    return p


class _MetaOnly:
    """The `meta` of a calendar being rebuilt, for `meta_token()`."""

    def __init__(self, meta: Mapping) -> None:
        self.meta = meta


def upgrade_calendar(calendar: Any) -> Calendar:
    """Bring a calendar to the current form.

    Converts a calendar stored in an earlier form; one that needs no
    conversion is returned as it is.

    * The earlier layout (bare labels in the timeframe columns and a
      `timeslice` column) becomes nested members, with the finest timeframe
      as the leaf column; the leaf ids are the former `timeslice` values.
    * The timeframes `DAYHOUR` and `HOURTYPE` become `HOUR`. A calendar of
      hour-type blocks stored in an earlier form keeps the hours its blocks
      had then, recorded in `meta["hour_blocks"]`.
    * A leaftable without `total` held the part of the year in `share` and
      hours in `weight`; it is stated as share, width and weight, with the
      units recorded in `meta["units"]` and the coverage of a subset
      re-keyed to `total`.
    * The coverage class `representative` becomes `averaged`.

    A core scale that holds a calendar (one read with `cls="core"`, or
    reopened from a dataset store) is accepted as well. The functions of the
    package apply the same conversion to their calendar argument.
    """
    if not isinstance(calendar, Calendar):
        if ns.scale_is(calendar):
            return _upgrade_calendar(calendar)
        _stop("`%s` must be a Calendar object", "calendar")
    return _upgrade_calendar(calendar)


# The shared engine's subset and collapse ----------------------------------------


@ns.scale_payload_slice.register(Calendar)
def _calendar_slice(x: Calendar, i: Sequence[int]) -> Calendar:
    lt = x.leaftable
    if "total" not in lt.column_names:
        return x
    meta = dict(x.meta)
    meta["year_fraction"] = float(sum(lt["total"].to_pylist()))
    # a subset is classed as one, whatever the class of its source
    if meta.get("coverage") is not None:
        meta["coverage_class"] = "sampled"
    return ns.scale_set_props(x, meta=freeze_meta(meta))


@ns.scale_payload_collapse.register(Calendar)
def _calendar_collapse(x: Calendar, map: Sequence[int | None]) -> Calendar:
    frames = list(x.frames)
    finest = frames[-1]
    lt = x.leaftable
    if x.leaf != finest and x.leaf in lt.column_names:
        lt = lt.drop_columns([x.leaf])
    meta = dict(x.meta)
    for nm in _PER_FRAME_META:
        if not isinstance(meta.get(nm), Mapping):
            continue
        kept = {k: v for k, v in meta[nm].items() if k in frames}
        if kept:
            meta[nm] = kept
        else:
            del meta[nm]
    if "HOUR" not in frames:
        meta.pop("hour_blocks", None)
    if not all(c in lt.column_names for c in ("share", "width", "weight")):
        total = lt["total"].to_pylist()
        if any(t <= 0 for t in total):
            _stop("a timeslice merged from timeslices that are all left "
                  "out (weight 0) has no length here; use prune_calendar()")
        unit = calendar_units(meta, frames).get(finest)
        cols = {"share": total, "width": [1.0] * len(total),
                **{f: _strs(lt, f) for f in frames}}
        length = merged_lengths(total, total, unit, year_hours(cols, frames))
        for nm in ("share", "width", "weight"):
            lt = lt.append_column(nm, pa.array(length[nm], pa.float64()))
        lt = with_lengths(lt, frames)
    return ns.scale_set_props(x, leaftable=lt, leaf=finest, meta=freeze_meta(meta))


# Definition files ---------------------------------------------------------------


@ns.scale_write_payload.register(Calendar)
def _calendar_write_payload(x: Calendar, dir: Path | None, header: dict) -> dict:
    header = dict(header)
    vectors = [v for v in header.get("meta_vectors", []) if v not in _R_LIST_META]
    if vectors:
        header["meta_vectors"] = vectors
    else:
        header.pop("meta_vectors", None)
    return header


@ns.scale_read_payload.register(Calendar)
def _calendar_read_payload(x: Any, dir: Path | None, header: Mapping) -> Calendar:
    """A Calendar from the core scale `read_scale()` rebuilds.

    A definition written in an earlier form is converted as
    `upgrade_calendar()` converts a stored object. A calendar held in the
    record of a subset's source is written as a reference, so it does not
    come back: the entry is dropped and the record marked `rebuild = False`.
    """
    p = _calendar_raw(x)
    meta = p["meta"]
    if isinstance(meta.get("member_labels"), Mapping):
        meta["member_labels"] = {k: dict(v) for k, v in meta["member_labels"].items()}
    for nm in ("units", "coverage", "parent_totals"):
        if isinstance(meta.get(nm), Mapping):
            meta[nm] = {k: float(v) for k, v in meta[nm].items()}
    for nm in ("tokens", "alignment", "cycle"):
        if isinstance(meta.get(nm), Mapping):
            meta[nm] = dict(meta[nm])
    if isinstance(meta.get("hour_blocks"), Mapping):
        meta["hour_blocks"] = {k: tuple(int(z) for z in _as_list(v))
                               for k, v in meta["hour_blocks"].items()}
    if isinstance(meta.get("year_fraction"), int):
        meta["year_fraction"] = float(meta["year_fraction"])
    rec = meta.get("sampled_from")
    if isinstance(rec, Mapping) and rec.get("calendar") is not None \
            and not isinstance(rec["calendar"], Calendar):
        rec = {k: v for k, v in rec.items() if k != "calendar"}
        rec["rebuild"] = False
        meta["sampled_from"] = rec
    if _is_old_layout(x):
        p = _raw_nested(p)
    p = _raw_rename_frame(p, "DAYHOUR", "HOUR")
    p = _raw_rename_frame(p, "HOURTYPE", "HOUR")
    if "total" not in p["lt"].column_names:
        p = _raw_arrange(p)
    if p["meta"].get("coverage_class") == "representative":
        p["meta"]["coverage_class"] = "averaged"
    return _calendar_from_raw(p)


ns.register_scale_class(Calendar)


# The parts of a calendar --------------------------------------------------------


@ns.scale_payload_parts.register(Calendar)
def _calendar_parts(x: Calendar) -> list[dict] | None:
    finest = x.frames[-1]
    unit = calendar_units(x.meta, x.frames).get(finest)
    notes = {
        "share": ("one unit: the timeslice's own length, as a fraction of the year"
                  if unit is None else
                  "one unit of %s (%g h), as a fraction of the year" % (finest, unit)),
        "width": "length on the time axis, in units",
        "weight": "times the timeslice repeats; 0 leaves it out",
        "total": "share x width x weight: the part of the year it stands for"}
    have = [k for k in notes if k in x.leaftable.column_names]
    if not have:
        return None
    return [{"part": k, "parent": "leaftable", "note": notes[k]} for k in have]


def calendar_id(calendar: Calendar) -> str:
    """The identity of a calendar, `"<name>@<hash>"`: the hash covers the
    leaf column, the timeframes and the members of every leaf timeslice, and
    is the same in R and Python. Lengths, units and metadata do not enter."""
    from ._utils import _check_calendar

    return ns.scale_id(_check_calendar(calendar))


def calendar_tree(calendar: Calendar) -> ns.ScaleTree:
    """The parts of a calendar as a tree, each marked `fixed` (it enters the
    identity), `derived` or `mutable`."""
    from ._utils import _check_calendar

    return ns.scale_tree(_check_calendar(calendar))
