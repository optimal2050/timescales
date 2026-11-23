"""Replay specs/golden/*: the language-neutral cases written by
tools/specs/make_goldens.R (a port of its `load_structure()`,
`spec_leaftable()`, `spec_join()` and `run_spec_op()`)."""
import csv
import math
import warnings
from pathlib import Path

import pyarrow as pa
import pytest
import yaml

import timescales as ts
from timescales.members import token_labels

SPECS = Path(__file__).resolve().parents[2] / "specs"
CASES = sorted(p for p in (SPECS / "golden").iterdir() if p.is_dir())
LENGTH_COLS = ["share", "width", "weight", "total"]


def load_structure(name):
    """A structure file: bare token labels per timeframe, the leaf id in
    `timeslice`, and `share`, `width`, `weight`; `year_fraction` is the part
    of the year the calendar was built for and `units` the declared units."""
    y = yaml.safe_load((SPECS / "calendars" / ("%s.yaml" % name)).read_text())
    rows = y["leaftable"]
    cols = {k: [r[k] for r in rows] for k in rows[0]}
    for c in ("share", "width", "weight"):
        cols[c] = [float(v) for v in cols[c]]
    tfs = y["timeframes"] if isinstance(y["timeframes"], list) else [y["timeframes"]]
    return ts.calendar_from_leaftable(
        pa.table(cols), timeframes=tfs, name=y["name"],
        year_fraction=float(y["year_fraction"]), layout="bare",
        units=y.get("units"))


def spec_leaftable(cal):
    """The leaftable in the form of the spec files: token labels in the
    timeframe columns and the leaf id in `timeslice`."""
    lt = ts.calendar_leaftable(cal)
    tfs = ts.calendar_timeframes(cal)
    cols = {tf: token_labels(cal, tf) for tf in tfs}
    cols["timeslice"] = ts.calendar_timeslices(cal)
    for c in LENGTH_COLS:
        cols[c] = lt[c].to_pylist()
    return pa.table(cols)


def spec_join(x, src, timeframes, meta):
    """The timeframe columns a join attaches, as bare labels: the token
    column takes the place of the member column."""
    out = ts.join_calendar(x, src, timeframes=timeframes or None, meta=meta,
                           as_factor=False, tokens=bool(timeframes))
    for c in [c for c in out.column_names if ".token." in c]:
        plain = c.replace(".token.", ".", 1)
        out = out.set_column(out.column_names.index(plain), plain, out[c])
        out = out.drop_columns([c])
    return out


def run_spec_op(spec):
    rows = spec.get("input") or []
    x = pa.Table.from_pylist(rows) if rows else pa.table({})
    p = spec["params"]
    src = load_structure(spec["structure"])
    op = spec["op"]
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        if op == "recast":
            out = ts.recast_calendar(x, src, load_structure(p["to"]), year=p["year"],
                                     rule=p["rule"], by=p.get("by"),
                                     na_action=p.get("na_action", "drop"))
        elif op == "recast_to_frame":
            out = ts.recast_calendar(x, src, p["to_timeframe"], year=p["year"],
                                     rule=p["rule"], by=p.get("by"))
        elif op == "join":
            out = spec_join(x, src, p.get("timeframes"), bool(p.get("meta")))
        elif op == "filter":
            out = spec_leaftable(ts.filter_calendar(src, p["timeframe"],
                                                    token=p["labels"]))
        elif op == "prune":
            out = spec_leaftable(ts.prune_calendar(src, p["timeframe"]))
        else:
            raise AssertionError("unknown op " + op)
    return out


def norm(v):
    if v is None or v == "NA":
        return None
    try:
        f = float(v)
    except (TypeError, ValueError):
        return str(v)
    return None if math.isnan(f) else f


def same(a, b):
    if isinstance(a, float) and isinstance(b, float):
        return math.isclose(a, b, rel_tol=1e-12, abs_tol=1e-12)
    return a == b


def test_every_golden_case_is_replayed():
    assert len(CASES) == 20


@pytest.mark.parametrize("name", sorted(
    p.stem for p in (SPECS / "calendars").glob("*.yaml")))
def test_structure_files_load(name):
    cal = load_structure(name)
    lt = ts.calendar_leaftable(cal)
    assert lt.column_names[-4:] == LENGTH_COLS
    total = lt["total"].to_pylist()
    for t, s, w, k in zip(total, lt["share"].to_pylist(), lt["width"].to_pylist(),
                          lt["weight"].to_pylist(), strict=True):
        assert t == pytest.approx(s * w * k, rel=1e-12)
    left_out = any(k == 0 for k in lt["weight"].to_pylist())
    assert (sum(total) < cal.meta["year_fraction"] - 1e-9) == left_out
    assert ts.calendar_coverage(cal)["total"] == pytest.approx(
        sum(total) / cal.meta["year_fraction"])


@pytest.mark.parametrize("case", CASES, ids=[c.name for c in CASES])
def test_spec_golden(case):
    spec = yaml.safe_load((case / "input.yaml").read_text())
    with (case / "expected.csv").open(newline="") as fh:
        expected = list(csv.DictReader(fh))
    got = run_spec_op(spec)
    cols = list(expected[0].keys())
    assert sorted(got.column_names) == sorted(cols)
    key = [c for c in ("id", "timeslice") if c in cols] or [cols[0]]
    rows = sorted(got.to_pylist(), key=lambda r: tuple(str(r[k]) for k in key))
    want = sorted(expected, key=lambda r: tuple(str(r[k]) for k in key))
    assert len(rows) == len(want)
    for r, w in zip(rows, want, strict=True):
        for c in cols:
            assert same(norm(r[c]), norm(w[c])), (c, r, w)
