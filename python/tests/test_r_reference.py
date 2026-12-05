"""The same calls in R and here: `tests/r/reference.R` runs them in the R
package of this repository and the results are compared with what this
binding returns -- local-day steps, the column order of a join, the row
order of a crosswalk, inputs without rows or without datetimes, the forms
of `year`, and message text.

Skipped when the R package sources or an Rscript with pkgload and jsonlite
are not available; the environment variable TIMESCALES_RSCRIPT names the
Rscript to run when the one on the path is not the one wanted. The checks
of the same behaviour that need no R are in `test_inputs.py`."""
import datetime as dt
import json
import os
import subprocess
import warnings
from pathlib import Path

import nestedscales as ns
import pyarrow as pa
import pytest
from _specs import REPO

import timescales as ts

R_SCRIPT = Path(__file__).with_name("r") / "reference.R"
RSCRIPT = os.environ.get("TIMESCALES_RSCRIPT") or "Rscript"
UTC = dt.timezone.utc


@pytest.fixture(scope="module")
def r(tmp_path_factory):
    if not (REPO / "DESCRIPTION").is_file():
        pytest.skip("the R package sources are not around this binding")
    out = tmp_path_factory.mktemp("r") / "reference.json"
    try:
        run = subprocess.run([RSCRIPT, str(R_SCRIPT), str(REPO), str(out)],
                             capture_output=True, text=True, timeout=600)
    except (OSError, subprocess.SubprocessError) as e:
        pytest.skip("Rscript could not be run: %s" % e)
    if run.returncode != 0 or not out.is_file():
        pytest.skip("the R reference script did not run: %s" % run.stderr[-500:])
    return json.loads(out.read_text(encoding="utf-8"))


@pytest.fixture(autouse=True)
def _clean():
    ts.clear_calendar_maps(registry=True)
    yield
    ts.clear_calendar_maps(registry=True)


def iso(arr):
    return [None if v is None else v.astimezone(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")
            for v in arr.to_pylist()]


def columns(t):
    out = {}
    for c in t.column_names:
        col = t[c]
        if pa.types.is_timestamp(col.type):
            out[c] = iso(col)
        elif pa.types.is_dictionary(col.type):
            out[c] = col.cast(pa.string()).to_pylist()
        else:
            out[c] = col.to_pylist()
    return out


def caught(fn):
    """(warnings, value) of a call."""
    with warnings.catch_warnings(record=True) as rec:
        warnings.simplefilter("always")
        value = fn()
    return [str(w.message) for w in rec
            if issubclass(w.category, ns.NestedScalesWarning)], value


def flat(v):
    """jsonlite writes a length-one vector as a list of one."""
    return [z[0] if isinstance(z, list) and len(z) == 1 else z for z in v]


def empty_data():
    return pa.table({"datetime": pa.array([], pa.timestamp("s", tz="UTC")),
                     "v": pa.array([], pa.float64()),
                     "id": pa.array([], pa.string())})


def missing_data():
    return pa.table({"datetime": pa.array([None, None], pa.timestamp("s", tz="UTC")),
                     "v": [1.0, 2.0]})


def test_local_day_steps(r):
    for key, year, by, tz in (("dstday_2021", 2021, "DSTday", "Europe/Berlin"),
                              ("dstday_2020_two", 2020, "2 DSTdays", "Europe/Berlin"),
                              ("dstday_new_york", 2021, "DSTday",
                               "America/New_York")):
        got = ts.base_calendar(year, by=by, tz=tz)
        assert iso(got["datetime"]) == r[key], key


def test_join_columns_and_key_check(r):
    d = pa.table({"timeslice": ["m02_h05", "m01_h00"], "v": [1.0, 2.0]})
    out = ts.join_calendar(d, ts.calendar("m12_h24"), timeframes=True, tokens=True,
                           meta=True)
    assert out.column_names == r["join_columns"]
    keyed = pa.table({"m12": ["m01", "zz"], "v": [1.0, 2.0]})
    m12 = ts.calendar("m12")
    w, out = caught(lambda: ts.join_calendar(keyed, m12, timeframes=True, meta=True))
    assert out.column_names == r["join_columns_keyed"]
    w, out = caught(lambda: ts.join_calendar(keyed, m12))
    assert w == flat(r["join_keyed"]["warnings"])
    assert columns(out) == r["join_keyed"]["value"]
    with pytest.raises(ns.NestedScalesError) as e:
        ts.join_calendar(pa.table({"m12": ["yy", "zz"]}), m12)
    assert [str(e.value)] == r["join_keyed_unknown"]


def test_tables_without_rows_or_datetimes(r):
    m12 = ts.calendar("m12")
    out = ts.join_calendar(empty_data(), m12, timeframes=True, meta=True)
    assert out.num_rows == 0 and out.column_names == r["join_empty"]
    w, out = caught(lambda: ts.join_calendar(missing_data(), m12))
    assert w == flat(r["join_missing"]["warnings"])
    assert columns(out) == r["join_missing"]["value"]
    out = ts.recast_from_datetime(empty_data(), m12, rule="sum")
    assert out.num_rows == 0 and out.column_names == r["from_datetime_empty"]
    w, out = caught(lambda: ts.recast_from_datetime(missing_data(), m12, rule="sum"))
    assert w == flat(r["from_datetime_missing"]["warnings"])
    assert columns(out) == r["from_datetime_missing"]["value"]


def test_crosswalk_row_order(r):
    got = ts.calendar_map_between(ts.calendar("s4"), ts.calendar("fy04_q4"),
                                  [2020, 2021])
    want = r["map_order"]
    assert got.column_names == list(want)
    for c in ("year", "s4", "fy04_q4", "n_from", "n_overlap"):
        assert got[c].to_pylist() == want[c], c
    assert got["w"].to_pylist() == pytest.approx(want["w"], rel=1e-12)
    # a target the grid point has none of sorts last within its source
    got = ts.calendar_map_between(ts.calendar("d366"), ts.calendar("d360"), 2020)
    want = r["map_order_uncovered"]
    assert None in want["d360"]
    for c in ("year", "d366", "d360", "n_from", "n_overlap"):
        assert got[c].to_pylist() == want[c], c


def test_empty_inputs(r):
    cal = ts.calendar("d365_h24")
    got = {
        "datetime_to_timeslice": len(ts.datetime_to_timeslice([], cal)),
        "dtm2tsl": len(ts.dtm2tsl([], cal)),
        "tsl2hour": len(ts.tsl2hour([], cal)),
        "tsl2yday": len(ts.tsl2yday([], cal)),
        "tsl2month": len(ts.tsl2month([], cal)),
        "tsl2dtm": len(ts.tsl2dtm([], cal, 2021)),
        "hour2HOUR": len(ts.hour2HOUR([])),
        "yday2YDAY": len(ts.yday2YDAY([])),
    }
    assert got == {k: v[0] for k, v in r["empty_lengths"].items()}


def test_forms_of_year(r):
    m12 = ts.calendar("m12")
    assert sorted(set(ts.expand_calendar(m12, 2021.7)["year"].to_pylist())) == \
        r["year_real"]
    assert sorted(set(ts.expand_calendar(m12, "2021")["year"].to_pylist())) == \
        r["year_string"]
    assert sorted(set(ts.expand_calendar(m12, ["2020", "2021"])["year"]
                      .to_pylist())) == r["year_several"]
    assert sorted(set(ts.base_calendar("2021", by="day")["year"].to_pylist())) == \
        r["year_base"]
    assert iso(ts.tsl2dtm(["m01", "m02"], m12, "2021")) == r["year_tsl2dtm"]
    d = pa.table({"timeslice": ts.calendar_timeslices(m12), "v": [1.0] * 12})
    out = ts.recast_calendar(d, m12, ts.calendar("q4"), "2021", rule="sum")
    assert columns(out) == r["year_recast"]
    with pytest.raises(ns.NestedScalesError) as e:
        ts.expand_calendar(m12, None)
    assert [str(e.value)] == r["year_text"]


def test_token_message(r):
    with pytest.raises(ns.NestedScalesError) as e:
        ts.register_calendar_token("zz1", "MONTH", lambda: 1)
    assert [str(e.value)] == r["token_message"]
