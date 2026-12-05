"""Definition files across the two bindings: R writes -> Python reads, and
Python writes -> R reads, for an averaged calendar, a calendar of hour
blocks, a sample with its source record, a calendar with timeslices left
out, a fiscal design and a sample of a hand-built calendar.

The R half runs tests/r/roundtrip.R and is skipped when Rscript or the R
packages are unavailable; the environment variable TIMESCALES_RSCRIPT names
the Rscript to run when the one on the path is not the one wanted."""
import math
import os
import subprocess
from pathlib import Path

import nestedscales as ns
import pyarrow as pa
import pytest

import timescales as ts

REPO = Path(__file__).resolve().parents[2]
R_SCRIPT = Path(__file__).with_name("r") / "roundtrip.R"
RSCRIPT = os.environ.get("TIMESCALES_RSCRIPT") or "Rscript"


def left_out(name, timeframe, keep):
    cal = ts.calendar(name)
    lt = cal.leaftable
    w = [z if m in keep else 0.0
         for z, m in zip(lt["weight"].to_pylist(), lt[timeframe].to_pylist(),
                         strict=True)]
    lt = lt.set_column(lt.column_names.index("weight"), "weight",
                       pa.array(w, pa.float64()))
    return ts.Calendar(leaftable=lt, timeframes=cal.timeframes, members=cal.members,
                       meta=cal.meta)


def custom():
    return ts.calendar_from_leaftable(
        pa.table({"PART": ["a", "a", "b", "b"], "STEP": ["a_1", "a_2", "b_1", "b_2"],
                  "share": [0.1, 0.2, 0.3, 0.4]}),
        timeframes=["PART", "STEP"], name="custom")


def cases():
    return {
        "averaged": ts.calendar("s4_h24"),
        "blocks": ts.calendar("s4_hp3"),
        "sample": ts.filter_calendar(ts.calendar("d365_h24"), "YDAY",
                                     ["d015", "d196"]),
        "left_out": left_out("s4_h24", "SEASON", {"WIN"}),
        "fiscal": ts.calendar("fy04_q4_h24"),
        "sample_custom": ts.filter_calendar(custom(), "PART", "a"),
    }


def close(a, b):
    """Equal, numbers to a relative 1e-12 (a sum is accumulated in extended
    precision by R)."""
    if isinstance(a, bool) or isinstance(b, bool):
        return a is b
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return math.isclose(a, b, rel_tol=1e-12, abs_tol=1e-15)
    if isinstance(a, dict) and isinstance(b, dict):
        return list(a) == list(b) and all(close(a[k], b[k]) for k in a)
    if isinstance(a, (list, tuple)) and isinstance(b, (list, tuple)):
        return len(a) == len(b) and all(close(x, y) for x, y in zip(a, b, strict=True))
    return a == b


def same_calendar(got, want):
    assert type(got) is ts.Calendar
    assert got.frames == want.frames and got.leaf == want.leaf
    assert got.members == want.members
    assert got.leaftable.schema.equals(want.leaftable.schema)
    assert close(got.leaftable.to_pydict(), want.leaftable.to_pydict())
    assert ts.calendar_id(got) == ts.calendar_id(want)
    assert ts.calendar_source(got, record=True) == ts.calendar_source(want,
                                                                      record=True)
    gm, wm = dict(got.meta), dict(want.meta)
    # a calendar held in the record does not travel in a definition file
    rec = wm.get("sampled_from")
    if isinstance(rec, dict) and "calendar" in rec:
        wm["sampled_from"] = {"name": rec["name"], "id": rec["id"], "rebuild": False}
    assert set(gm) == set(wm)
    for k in wm:
        assert close(gm[k], wm[k]), k


def _r_available():
    # the R half loads the R package from the repository this binding is in
    if not (REPO / "DESCRIPTION").is_file():
        return False
    try:
        run = subprocess.run(
            [RSCRIPT, "-e", "stopifnot(requireNamespace('pkgload', quietly = TRUE),"
                            " packageVersion('nestedscales') >= '0.3.0')"],
            capture_output=True, text=True, timeout=120)
    except (OSError, subprocess.SubprocessError):
        return False
    return run.returncode == 0


def test_python_round_trip(tmp_path):
    for nm, cal in cases().items():
        for tables, path in (("inline", "%s.json" % nm), ("arrow", "%s.scale" % nm)):
            back = ns.read_scale(ns.write_scale(cal, tmp_path / path, tables=tables))
            same_calendar(back, cal)
    # the source of a catalog sample is rebuilt; a held one does not travel
    c = cases()
    back = ns.read_scale(tmp_path / "sample.json")
    assert ts.calendar_source(back) == ts.calendar("d365_h24")
    back = ns.read_scale(tmp_path / "sample_custom.json")
    assert ts.calendar_source(c["sample_custom"]) == custom()
    assert ts.calendar_source(back) is None


@pytest.mark.skipif(not _r_available(),
                    reason="the R package sources and an Rscript with pkgload "
                           "and nestedscales >= 0.3.0 are needed")
def test_definitions_cross_the_bindings(tmp_path):
    r_dir, py_dir = tmp_path / "r", tmp_path / "py"
    r_dir.mkdir()
    py_dir.mkdir()
    run = subprocess.run([RSCRIPT, str(R_SCRIPT), str(REPO), "write", str(r_dir)],
                         capture_output=True, text=True)
    assert run.returncode == 0, run.stderr
    built = cases()
    assert sorted(p.stem for p in r_dir.iterdir()) == sorted(built)
    # R -> Python: tables, metadata and identity are those of the calendar
    # this binding builds
    for nm, cal in built.items():
        same_calendar(ns.read_scale(r_dir / ("%s.json" % nm)), cal)
    # Python -> R
    for nm, cal in built.items():
        ns.write_scale(cal, py_dir / ("%s.json" % nm))
    run = subprocess.run([RSCRIPT, str(R_SCRIPT), str(REPO), "check", str(py_dir),
                          str(r_dir)], capture_output=True, text=True)
    assert run.returncode == 0, run.stderr
    assert sorted(run.stdout.split()) == sorted(
        w for nm in built for w in ("OK", nm)), run.stdout
