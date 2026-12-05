"""Replay specs/json/*.json, written by tools/specs/make_json_goldens.R from
the R sources: construction, datetimes, grids and maps, recast, navigation,
conversions -- results, warnings and error messages.

A case may hold `warm`, calls to make first with no cache cleared in
between: its result must be the same with and without them. A table result
without rows lists its `columns`, in order."""
import datetime as dt
import json
import math
import warnings

import nestedscales as ns
import pyarrow as pa
import pytest
from _specs import require_specs

import timescales as ts

JSON = require_specs("json") / "json"
TOPICS = ["construct", "datetime", "grid", "recast", "navigate", "convert"]
# the cases the files held when the counter was last looked at: fewer means
# a file or a block of cases went missing
MIN_CASES = 390
CASES = [(t, i, c) for t in TOPICS
         for i, c in enumerate(json.loads((JSON / ("%s.json" % t)).read_text(
             encoding="utf-8"))["cases"])]

@pytest.fixture(autouse=True)
def _fresh_maps():
    ts.clear_calendar_maps()


def parse_iso(s):
    if s is None:
        return None
    return dt.datetime.strptime(s, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=dt.timezone.utc)


def build_cal(spec):
    """A calendar spec: catalog name and arguments, then `filter` (members
    of a timeframe to keep), `leave_out` (the leaf timeslices outside the
    named members get weight 0, the rows stay) and `prune`."""
    args = spec.get("args") or {}
    if isinstance(args, list):
        args = {}
    x = ts.calendar(spec["name"], **args)
    if spec.get("filter"):
        tf, members = spec["filter"]
        x = ts.filter_calendar(x, tf, timeslice=members)
    if spec.get("leave_out"):
        tf, members = spec["leave_out"]
        keep = set([members] if isinstance(members, str) else members)
        lt = ts.calendar_leaftable(x)
        w = [z if m in keep else 0.0
             for z, m in zip(lt["weight"].to_pylist(), lt[tf].to_pylist(), strict=True)]
        lt = lt.set_column(lt.column_names.index("weight"), "weight",
                           pa.array(w, pa.float64()))
        x = ts.Calendar(leaftable=lt, timeframes=x.timeframes, members=x.members,
                        meta=x.meta)
    if spec.get("prune"):
        x = ts.prune_calendar(x, spec["prune"])
    return x


def build_table(spec):
    cols = {}
    for name, vals in spec["columns"].items():
        ty = spec["types"][name]
        if ty == "string":
            cols[name] = pa.array(vals, pa.string())
        elif ty == "datetime":
            cols[name] = pa.array([parse_iso(v) for v in vals],
                                  pa.timestamp("s", tz="UTC"))
        else:
            cols[name] = pa.array(vals, pa.float64())
    return pa.table(cols)


def decode(a):
    if isinstance(a, dict):
        if "calendar" in a:
            return build_cal(a["calendar"])
        if "table" in a:
            return build_table(a["table"])
        if "datetime" in a:
            vals = a["datetime"] if isinstance(a["datetime"], list) else [a["datetime"]]
            arr = pa.array([parse_iso(v) for v in vals], pa.timestamp("s", tz="UTC"))
            tz = a.get("tz")
            return arr.cast(pa.timestamp("s", tz=tz)) if tz else arr
    return a


def call_args(args):
    if isinstance(args, list):
        return [decode(v) for v in args], {}
    pos = [decode(v) for k, v in args.items() if k.isdigit()]
    kw = {k: decode(v) for k, v in args.items() if not k.isdigit()}
    return pos, kw


def norm(v):
    if isinstance(v, bool):
        return float(v)
    if isinstance(v, float):
        return None if math.isnan(v) else float("%.10g" % v)
    if isinstance(v, int):
        return float(v)
    if isinstance(v, dt.datetime):
        return v.astimezone(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    if isinstance(v, dict):
        return {k: norm(z) for k, z in v.items()}
    if isinstance(v, (list, tuple)):
        return [norm(z) for z in v]
    return v


def row_key(r):
    return tuple(sorted((k, norm(v)) for k, v in r.items()))


def rows(t):
    if not isinstance(t, pa.Table):
        t = ns.backend_pull(t)
    return [row_key(r) for r in t.to_pylist()]


def strs(v):
    return [v] if isinstance(v, str) else list(v)


def describe(x):
    lt = ts.calendar_leaftable(x)
    m = x.meta
    small = lt.num_rows <= 400
    sub = lt if small else pa.concat_tables([lt.slice(0, 30),
                                             lt.slice(lt.num_rows - 30)])
    return {
        "frames": list(x.frames), "members": {k: list(v) for k, v in x.members.items()},
        "leaf": x.leaf,
        "n": lt.num_rows, "share_sum": sum(lt["share"].to_pylist()),
        "width_sum": sum(lt["width"].to_pylist()),
        "weight_sum": sum(lt["weight"].to_pylist()),
        "total_sum": sum(lt["total"].to_pylist()), "name": m.get("name"),
        "parent_name": m.get("parent_name"),
        "year_fraction": m.get("year_fraction", 1),
        "tokens": m.get("tokens"), "units": m.get("units"),
        "id": ts.calendar_id(x),
        "sampled_from": ts.calendar_source(x, record=True),
        "alignment": m.get("alignment"),
        "year_start": m.get("year_start"),
        "utc_offset_minutes": m.get("utc_offset_minutes"),
        "coverage_class": m.get("coverage_class"), "regularity": m.get("regularity"),
        "coverage": m.get("coverage"), "leaftable": sub, "leaftable_complete": small}


def compare_calendar(got, value):
    d = describe(got)
    value = dict(value)
    lt_want = value.pop("leaftable")
    lt_got = d.pop("leaftable")
    # jsonlite writes a one-element vector as a scalar and an empty list as {}
    value["frames"] = strs(value["frames"])
    value["members"] = {k: strs(v) for k, v in value["members"].items()}
    for k in ("tokens", "units", "alignment", "coverage", "sampled_from"):
        if not value.get(k):
            value[k] = None
        if not d.get(k):
            d[k] = None
    assert set(value) <= set(d)
    for k in value:
        assert norm(d[k]) == norm(value[k]), k
    assert rows(lt_got) == [row_key(r) for r in lt_want]


def columns_of(want):
    """The columns a table result states: those listed for a table without
    rows, those of the first row otherwise."""
    if "columns" in want:
        return strs(want["columns"])
    return list(want["value"][0]) if want["value"] else None


def compare(got, want, ordered):
    kind = want["kind"]
    if kind == "null":
        assert got is None
        return
    value = want["value"]
    if kind == "calendar":
        compare_calendar(got, value)
    elif kind == "table":
        if not isinstance(got, pa.Table):
            got = ns.backend_pull(got)
        cols = columns_of(want)
        if cols is not None:
            assert got.column_names == cols
        have = rows(got)
        exp = [row_key(r) for r in value]
        if ordered:
            assert have == exp
        else:
            assert sorted(have, key=repr) == sorted(exp, key=repr)
    elif kind == "list":
        assert norm(dict(got)) == norm(value)
    else:
        if isinstance(got, (pa.Array, pa.ChunkedArray)):
            got = got.to_pylist()
        if isinstance(got, dict):
            got = list(got.values())
        if isinstance(got, (str, int, float)):
            got = [got]
        vals = value if isinstance(value, list) else [value]
        assert norm(list(got)) == norm(vals)


def label(c):
    return "%s:%s(%s)" % (c[0], c[2]["fn"], c[1])


@pytest.mark.parametrize("case", CASES, ids=[label(c) for c in CASES])
def test_json_golden(case):
    _, _, c = case
    warm = c.get("warm") or []
    for w in [warm] if isinstance(warm, dict) else warm:
        w_pos, w_kw = call_args(w["args"])
        with warnings.catch_warnings():
            warnings.simplefilter("ignore")
            getattr(ts, w["fn"])(*w_pos, **w_kw)
    fn = getattr(ts, c["fn"])
    pos, kw = call_args(c["args"])
    with warnings.catch_warnings(record=True) as rec:
        warnings.simplefilter("always")
        if c["error"]:
            with pytest.raises(ns.NestedScalesError) as e:
                fn(*pos, **kw)
            assert str(e.value) == c["message"]
            return
        got = fn(*pos, **kw)
    assert [str(w.message) for w in rec
            if issubclass(w.category, ns.NestedScalesWarning)] == strs(c["warnings"])
    compare(got, c["value"], c["ordered"])


def test_every_json_case_is_replayed():
    files = sorted(JSON.glob("*.json"))
    assert sorted(f.stem for f in files) == sorted(TOPICS)
    held = sum(len(json.loads(f.read_text(encoding="utf-8"))["cases"])
               for f in files)
    assert len(CASES) == held
    assert held >= MIN_CASES
