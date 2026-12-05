"""Inputs and the edges of the interface: the forms of a datetime and of a
year, inputs without rows, argument shapes and keywords, what is shared
between calendars, where a warning points, the cache of the crosswalk
between calendars, and the object protocol of a Calendar.

`test_r_reference.py` runs the same behaviour against R where R defines
it; the values here were taken from R and need none."""
import datetime as dt
import time
import warnings

import nestedscales as ns
import numpy as np
import pyarrow as pa
import pytest
from nestedscales import NestedScalesError

import timescales as ts

UTC = dt.timezone.utc


@pytest.fixture(autouse=True)
def _clean():
    ts.clear_calendar_rules()
    ts.clear_calendar_conversions()
    ts.clear_calendar_maps(registry=True)
    yield
    ts.clear_calendar_rules()
    ts.clear_calendar_conversions()
    ts.clear_calendar_maps(registry=True)


def iso(arr):
    return [None if v is None else v.astimezone(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")
            for v in arr.to_pylist()]


# Datetimes ----------------------------------------------------------------------


def test_numpy_datetimes_of_any_unit():
    cal = ts.calendar("d365_h24")
    for unit in ("D", "h", "s", "ms", "us", "ns"):
        x = np.array(["2021-02-01T05", "NaT"], dtype="datetime64[%s]" % unit)
        want = "d032_h00" if unit == "D" else "d032_h05"
        assert ts.datetime_to_timeslice(x, cal) == [want, None], unit
    assert ts.datetime_to_timeslice(np.datetime64("2021-02-01T05"), cal) == \
        ["d032_h05"]
    assert ts.as_timeframe(np.array(["2021-03"], dtype="datetime64[M]"),
                           "MONTH") == [3]
    assert ts.datetime_to_timeslice([np.datetime64("2021-02-01T05"),
                                     np.datetime64("NaT", "s")], cal) == [
        "d032_h05", None]


def test_datetime_scalars():
    cal = ts.calendar("d365_h24")
    assert ts.datetime_to_timeslice(dt.datetime(2021, 2, 1, 5), cal) == ["d032_h05"]
    assert ts.datetime_to_timeslice(dt.date(2021, 2, 1), cal) == ["d032_h00"]
    assert ts.as_timeframe(dt.datetime(2021, 2, 1, 5), "HOUR") == [5]
    assert ts.dtm2tsl(dt.datetime(2021, 2, 1, 5, tzinfo=UTC), "d365_h24") == \
        ["d032_h05"]


def test_naive_datetimes_are_utc():
    cal = ts.calendar("d365_h24")
    naive = dt.datetime(2021, 7, 1, 0, 30)
    assert ts.datetime_to_timeslice([naive], cal) == \
        ts.datetime_to_timeslice([naive.replace(tzinfo=UTC)], cal) == ["d182_h00"]
    arr = pa.array([naive], pa.timestamp("s"))
    assert ts.as_timeframe(arr, "HOUR") == [0]


def test_nanoseconds_are_truncated():
    cal = ts.calendar("d365_h24")
    ns_ = pa.array([1612155600123456789, -1], pa.int64()).cast(pa.timestamp("ns"))
    assert ts.datetime_to_timeslice(ns_, cal)[0] == "d032_h05"
    # one nanosecond before the epoch is still 1969
    assert ts.as_timeframe(ns_, "YEAR") == [2021, 1969]
    assert ts.as_timeframe(ns_, "SECOND")[1] == pytest.approx(59.999999)


def test_pandas_datetimes():
    pd = pytest.importorskip("pandas")
    cal = ts.calendar("d365_h24")
    stamp = pd.Timestamp("2021-02-01 05:00:00.123456789")
    assert ts.datetime_to_timeslice(stamp, cal) == ["d032_h05"]
    assert ts.datetime_to_timeslice([stamp, pd.NaT], cal) == ["d032_h05", None]
    series = pd.Series([stamp, pd.NaT]).astype("datetime64[ns]")
    assert ts.datetime_to_timeslice(series, cal) == ["d032_h05", None]
    index = pd.DatetimeIndex(["2021-06-30 22:30"], tz="UTC").tz_convert(
        "Europe/Berlin")
    assert ts.as_timeframe(index, "HOUR") == [0]


def test_what_is_not_a_datetime_is_refused():
    cal = ts.calendar("m12")
    for bad in ([1, 2], 5, [1.5], np.array([1, 2]), pa.array([1, 2]),
                [dt.datetime(2021, 1, 1), 3]):
        with pytest.raises(NestedScalesError, match="datetimes are required"):
            ts.datetime_to_timeslice(bad, cal)
    with pytest.raises(NestedScalesError, match="not character labels"):
        ts.datetime_to_timeslice(["2021-01-01"], cal)
    with pytest.raises(NestedScalesError, match="datetimes are required"):
        ts.recast_from_datetime(pa.table({"datetime": [1, 2], "v": [1.0, 2.0]}),
                                cal, rule="sum", key="datetime", year=2021)


def test_time_zones_known_and_unknown():
    cal = ts.calendar("m12")
    odd = pa.array([0], pa.int64()).cast(pa.timestamp("s", tz="Mars/Phobos"))
    with pytest.raises(NestedScalesError, match='unknown time zone: "Mars/Phobos"'):
        ts.datetime_to_timeslice(odd, cal)
    for call in (lambda: ts.expand_calendar(cal, 2021, tz="Mars/Phobos"),
                 lambda: ts.base_calendar(2021, tz="Mars/Phobos"),
                 lambda: ts.tsl2dtm(["m01"], cal, 2021, tz="Mars/Phobos"),
                 lambda: ts.base_calendar(2021, tz="+5:30"),
                 lambda: ts.base_calendar(2021, tz=5)):
        with pytest.raises(NestedScalesError, match="time zone"):
            call()
    # a fixed offset, as a pyarrow timestamp type may carry it
    half = pa.array([dt.datetime(2021, 1, 1, 0, 30, tzinfo=UTC)],
                    pa.timestamp("s", tz="+05:30"))
    assert ts.as_timeframe(half, "HOUR") == [6]
    assert ts.as_timeframe(half, "MINUTE") == [0]
    grid = ts.base_calendar(2021, by="day", tz="-03:00")
    assert iso(grid["datetime"])[0] == "2021-01-01T03:00:00Z"


def test_local_day_steps_across_both_clock_changes():
    grid = ts.base_calendar(2021, by="DSTday", tz="Europe/Berlin")
    got = iso(grid["datetime"])
    assert len(got) == 365
    # rows 1, 86-88, 100, 303-305 and 365 of the R grid
    assert [got[i - 1] for i in (1, 86, 87, 88, 100, 303, 304, 305, 365)] == [
        "2020-12-31T23:00:00Z", "2021-03-26T23:00:00Z", "2021-03-27T23:00:00Z",
        "2021-03-28T22:00:00Z", "2021-04-09T22:00:00Z", "2021-10-29T22:00:00Z",
        "2021-10-30T22:00:00Z", "2021-10-31T23:00:00Z", "2021-12-30T23:00:00Z"]
    steps = np.diff(grid["datetime"].cast(pa.int64()).to_numpy()) // 3600
    assert sorted(set(steps.tolist())) == [23, 24, 25]
    assert steps.tolist().count(23) == 1 and steps.tolist().count(25) == 1
    # absolute days drift off local midnight after the first change
    fixed = iso(ts.base_calendar(2021, by="day", tz="Europe/Berlin")["datetime"])
    assert fixed[99] == "2021-04-09T23:00:00Z"
    two = iso(ts.base_calendar(2021, by="2 DSTdays", tz="Europe/Berlin")["datetime"])
    assert two[:1] + two[43:45] == ["2020-12-31T23:00:00Z", "2021-03-27T23:00:00Z",
                                    "2021-03-29T22:00:00Z"]
    utc = ts.base_calendar(2021, by="DSTday")
    assert utc.equals(ts.base_calendar(2021, by="day"))


# Years --------------------------------------------------------------------------


def test_forms_of_a_year():
    m12 = ts.calendar("m12")
    ref = ts.expand_calendar(m12, 2021)
    for year in (2021.0, 2021.7, "2021", " 2021 ", "2021.0", np.int64(2021),
                 np.float64(2021.2), [2021], (2021.0,), np.array([2021]),
                 pa.array([2021]), pa.scalar(2021), range(2021, 2022)):
        assert ts.expand_calendar(m12, year).equals(ref), repr(year)
    assert ts.expand_calendar(m12, ["2020", 2021.0])["year"].to_pylist()[::365] == \
        [2020, 2020, 2021]
    assert ts.base_calendar("2021").equals(ts.base_calendar(2021))
    assert ts.base_calendar(2021.9).equals(ts.base_calendar(2021))
    assert iso(ts.tsl2dtm(["m01", "m02"], m12, "2021")) == [
        "2021-01-01T00:00:00Z", "2021-02-01T00:00:00Z"]
    assert iso(ts.tsl2dtm(["m01", "m02"], m12, [2021.0, "2022"])) == [
        "2021-01-01T00:00:00Z", "2022-02-01T00:00:00Z"]
    assert ts.tsl2month(["d032"], ts.calendar("d365"), year="2021") == [2]
    d = pa.table({"timeslice": ts.calendar_timeslices(m12), "v": [1.0] * 12})
    q4 = ts.calendar("q4")
    ref = ts.recast_calendar(d, m12, q4, 2021, rule="sum")
    assert ts.recast_calendar(d, m12, q4, "2021", rule="sum").equals(ref)
    assert ts.recast_calendar(d, m12, q4, 2021.0, rule="sum").equals(ref)
    assert ts.calendar_map_between(m12, q4, "2021").equals(
        ts.calendar_map_between(m12, q4, 2021))


def test_what_is_not_a_year_is_refused():
    m12, q4 = ts.calendar("m12"), ts.calendar("q4")
    d = pa.table({"timeslice": ts.calendar_timeslices(m12), "v": [1.0] * 12})
    for bad in (True, False, np.True_, None, "abc", "", [2021, "x"], [2021, True],
                float("nan"), float("inf"), [], dt.date(2021, 1, 1), [None],
                b"2021", 2021 + 0j):
        with pytest.raises(NestedScalesError, match="`year` must be one or more"):
            ts.expand_calendar(m12, bad)
        with pytest.raises(NestedScalesError, match="`years` must be one or more"):
            ts.base_calendar(bad)
        with pytest.raises(NestedScalesError, match="`year` must be one or more"):
            ts.calendar_map_between(m12, q4, bad)
        with pytest.raises(NestedScalesError, match="`year` must be a single"):
            ts.recast_calendar(d, m12, q4, bad, rule="sum")
    with pytest.raises(NestedScalesError, match="`year` must be one or more"):
        ts.tsl2dtm(["m01"], m12, True)
    with pytest.raises(NestedScalesError, match="`year` must be a single"):
        ts.recast_calendar(d, m12, q4, [2020, 2021], rule="sum")
    with pytest.raises(NestedScalesError, match="`year` must be a single"):
        ts.tsl2month(["d032"], ts.calendar("d365"), year=True)


# Inputs without rows ------------------------------------------------------------


def test_empty_datetime_inputs():
    cal = ts.calendar("d365_h24")
    for empty in ([], (), pa.array([], pa.timestamp("s", tz="UTC")),
                  pa.array([], pa.timestamp("us")),
                  np.array([], dtype="datetime64[s]"),
                  pa.chunked_array([], pa.timestamp("s"))):
        assert ts.datetime_to_timeslice(empty, cal) == []
        assert ts.dtm2tsl(empty, cal) == []
        assert ts.as_timeframe(empty, "MONTH") == []
    blocks = ts.calendar("s4_hp3")
    assert ts.datetime_to_timeslice([], blocks) == []
    assert ts.datetime_to_timeslice([None], cal) == [None]


def test_empty_timeslice_inputs():
    cal = ts.calendar("d365_h24")
    assert ts.tsl2hour([], cal) == []
    assert ts.tsl2yday([], cal) == []
    assert ts.tsl2month([], cal) == []
    assert ts.tsl2month([], ts.calendar("d365")) == []
    assert ts.as_timeframe([], "WDAY", calendar=cal, year=2021) == []
    assert ts.tsl2dtm([], cal, 2021).to_pylist() == []
    assert ts.hour2HOUR([]) == [] and ts.yday2YDAY([]) == []
    assert ts.hour2HOUR([], ts.calendar("s4_hp3")) == []
    assert ts.tsl2hour([None, "d001_h05"], cal) == [None, 5]
    assert ts.tsl2hour("d001_h05", cal) == [5]


def empty_data():
    return pa.table({"datetime": pa.array([], pa.timestamp("s", tz="UTC")),
                     "v": pa.array([], pa.float64()),
                     "id": pa.array([], pa.string())})


def missing_data():
    return pa.table({"datetime": pa.array([None, None], pa.timestamp("s", tz="UTC")),
                     "v": [1.0, 2.0], "id": ["a", "b"]})


def test_recast_from_datetime_without_datetimes():
    m12 = ts.calendar("m12")
    for year in (None, 2021):
        out = ts.recast_from_datetime(empty_data(), m12, year=year, rule="sum")
        assert out.num_rows == 0
        assert out.column_names == ["timeslice", "year", "id", "v"]
    with pytest.warns(ns.NestedScalesWarning, match="2 row.s. of `data` fall on"):
        out = ts.recast_from_datetime(missing_data(), m12, rule="sum")
    assert out.num_rows == 0 and out.column_names == ["timeslice", "year", "id", "v"]
    kept = ts.recast_from_datetime(missing_data(), m12, rule="sum", na_action="keep")
    assert kept.to_pydict() == {"timeslice": [None, None], "year": [None, None],
                                "id": ["a", "b"], "v": [1.0, 2.0]}
    with pytest.raises(NestedScalesError, match="2 row.s. of `data` fall on"):
        ts.recast_from_datetime(missing_data(), m12, rule="sum", na_action="error")
    pl = pytest.importorskip("polars")
    out = ts.recast_from_datetime(pl.from_arrow(empty_data()), m12, rule="sum")
    assert isinstance(out, pl.DataFrame) and out.columns == ["timeslice", "year",
                                                             "id", "v"]


def test_join_calendar_without_datetimes():
    m12 = ts.calendar("m12")
    out = ts.join_calendar(empty_data(), m12)
    assert out.num_rows == 0 and out.column_names == ["datetime", "v", "id", "m12"]
    out = ts.join_calendar(empty_data(), m12, timeframes=True, tokens=True,
                           meta=True, as_factor=False)
    assert out.num_rows == 0 and out.column_names == [
        "datetime", "v", "id", "m12", "m12.MONTH", "m12.token.MONTH", "m12.share",
        "m12.width", "m12.weight", "m12.total"]
    out = ts.join_calendar(missing_data(), m12, meta=True)
    assert out["m12"].to_pylist() == [None, None]
    assert out["m12.total"].to_pylist() == [None, None]
    # one datetime among missing ones dates the grid
    some = pa.table({"datetime": pa.array(
        [None, dt.datetime(2021, 3, 5, tzinfo=UTC)], pa.timestamp("s", tz="UTC"))})
    assert ts.join_calendar(some, m12)["m12"].to_pylist() == [None, "m03"]


# join_calendar ------------------------------------------------------------------


def test_join_column_order():
    cal = ts.calendar("m12_h24")
    d = pa.table({"timeslice": ["m02_h05", "m01_h00"], "v": [1.0, 2.0]})
    out = ts.join_calendar(d, cal, timeframes=["HOUR", "MONTH"], tokens=True,
                           meta=True)
    assert out.column_names == [
        "timeslice", "v", "m12_h24", "m12_h24.HOUR", "m12_h24.MONTH",
        "m12_h24.token.HOUR", "m12_h24.token.MONTH", "m12_h24.share",
        "m12_h24.width", "m12_h24.weight", "m12_h24.total"]
    assert ts.join_calendar(d, cal).column_names == ["timeslice", "v", "m12_h24"]
    keyed = d.rename_columns(["m12_h24", "v"])
    assert ts.join_calendar(keyed, cal, meta=True).column_names == [
        "m12_h24", "v", "m12_h24.share", "m12_h24.width", "m12_h24.weight",
        "m12_h24.total"]


def test_join_checks_a_key_named_as_the_calendar():
    m12 = ts.calendar("m12")
    keyed = pa.table({"m12": ["m01", "zz"], "v": [1.0, 2.0]})
    with warnings.catch_warnings(record=True) as rec:
        warnings.simplefilter("always")
        out = ts.join_calendar(keyed, m12)
    assert [str(w.message) for w in rec] == [
        "1 code(s) in `data$m12` are not timeslices of the calendar: zz"]
    assert out.equals(keyed)
    with pytest.raises(NestedScalesError, match="no rows of `data` matched"):
        ts.join_calendar(pa.table({"m12": ["yy", "zz"]}), m12)
    with warnings.catch_warnings():
        warnings.simplefilter("error")
        assert ts.join_calendar(keyed.slice(0, 1), m12).equals(keyed.slice(0, 1))


# The crosswalk between calendars ------------------------------------------------


def test_crosswalk_rows_are_sorted_by_code_point():
    m = ts.calendar_map_between(ts.calendar("s4"), ts.calendar("fy04_q4"),
                                [2020, 2021])
    assert m["year"].to_pylist() == [2020] * 8 + [2021] * 8
    assert m["s4"].to_pylist() == ["FAL", "FAL", "SPR", "SPR", "SUM", "SUM", "WIN",
                                   "WIN"] * 2
    assert m["fy04_q4"].to_pylist() == ["Q3", "Q4", "Q1", "Q2", "Q2", "Q3", "Q1",
                                        "Q4"] * 2
    # upper case sorts before lower case: the quarters of `odd` are, in
    # time, b, Q2, a, Q4
    odd = ts.calendar_from_leaftable(
        pa.table({"QUARTER": ["b", "Q2", "a", "Q4"], "share": [0.25] * 4}),
        timeframes="QUARTER", name="odd", row_order="given")
    m = ts.calendar_map_between(odd, ts.calendar("m12"), 2021)
    assert m["odd"].to_pylist() == ["Q2"] * 3 + ["Q4"] * 3 + ["a"] * 3 + ["b"] * 3
    assert m["m12"].to_pylist() == ["m%02d" % i for i in (4, 5, 6, 10, 11, 12, 7, 8,
                                                          9, 1, 2, 3)]
    # a missing target is last within its source timeslice
    part = ts.filter_calendar(ts.calendar("d365"), "YDAY",
                              ["d%03d" % i for i in range(1, 46)])
    m = ts.calendar_map_between(ts.calendar("m12"), part, 2021)
    feb = [b for a, b in zip(m["m12"].to_pylist(), m[m.column_names[2]].to_pylist(),
                             strict=True) if a == "m02"]
    assert feb == ["d%03d" % i for i in range(32, 46)] + [None]


def test_crosswalk_cache_is_keyed_on_what_places_datetimes():
    m12 = ts.calendar("m12")
    plain = ts.calendar("d365")
    first = ts.calendar_map_between(plain, m12, 2021)
    assert ts.calendar_map_between(ts.calendar("d365"), m12, 2021) is first

    def differs(other):
        assert other.meta["name"] == "d365"
        got = ts.calendar_map_between(other, m12, 2021)
        ts.clear_calendar_maps()
        fresh = ts.calendar_map_between(other, m12, 2021)
        ts.clear_calendar_maps()
        ts.calendar_map_between(plain, m12, 2021)
        assert got.equals(fresh)
        return not got.equals(first)

    assert differs(ts.calendar("d365", utc_offset_minutes=600))
    assert differs(ts.calendar("d365", year_start={"month": 4, "day": 1}))
    aligned = ts.Calendar(leaftable=plain.leaftable, timeframes=plain.timeframes,
                          members=plain.members,
                          meta={**plain.meta, "alignment": {"YDAY": "drop_last"}})
    assert differs(aligned) or ts.calendar_id(aligned) == ts.calendar_id(plain)
    # as a target too
    first_rev = ts.calendar_map_between(m12, plain, 2021)
    shifted = ts.calendar_map_between(
        m12, ts.calendar("d365", year_start={"month": 4, "day": 1}), 2021)
    assert not shifted.equals(first_rev)
    # the structure enters through the identity: same name, other members
    one = ts.calendar_from_leaftable(pa.table({"P": ["a", "b"], "share": [0.5, 0.5]}),
                                     timeframes="P", name="pair",
                                     tokens={"P": "none"})
    two = ts.calendar_from_leaftable(pa.table({"P": ["a", "c"], "share": [0.5, 0.5]}),
                                     timeframes="P", name="pair",
                                     tokens={"P": "none"})
    assert ts.calendar_id(one) != ts.calendar_id(two)


# Argument shapes and keywords ---------------------------------------------------


def test_year_start_shapes():
    assert ts.calendar("d365", year_start={"month": 4, "day": 1}).meta[
        "year_start"] == {"month": 4, "day": 1}
    for bad in ((4, 1), [4, 1], 4, "04-01", {"month": 4}, {"m": 4, "d": 1}):
        for build in (lambda ys: ts.calendar("d365", year_start=ys),
                      lambda ys: ts.calendar("m12_md365", year_start=ys),
                      lambda ys: ts.calendar_build("m12", year_start=ys),
                      lambda ys: ts.calendar_from_leaftable(
                          pa.table({"P": ["a"], "share": [1.0]}), "P",
                          year_start=ys)):
            with pytest.raises(NestedScalesError,
                               match="`year_start` must be a mapping"):
                build(bad)


def test_token_expansion_of_the_wrong_shape():
    msg = (r"`expand\(\)` must return a data.frame\(label, share\) with unique "
           "labels and share summing to 1")
    for bad in (lambda: 1, lambda: None, lambda: {"a": 1}, lambda: "x",
                lambda: {"label": ["a"], "share": ["x"]},
                lambda: {"label": ["a", "a"], "share": [0.5, 0.5]},
                lambda: {"label": ["a", "b"], "share": [0.5, 0.6]}):
        with pytest.raises(NestedScalesError, match=msg):
            ts.register_calendar_token("zz1", "MONTH", bad)
    assert "zz1" not in ts.list_calendar_tokens()

    def broken():
        raise RuntimeError("the function's own failure")

    with pytest.raises(RuntimeError, match="own failure"):
        ts.register_calendar_token("zz1", "MONTH", broken)


def test_as_timeframe_refuses_unknown_keywords():
    when = [dt.datetime(2021, 3, 1, tzinfo=UTC)]
    with pytest.raises(TypeError, match="yeer"):
        ts.as_timeframe(when, "MONTH", yeer=2021)
    with pytest.raises(TypeError, match="calender"):
        ts.as_timeframe(["m01"], "MONTH", calender="m12")
    assert ts.as_timeframe(["m01"], "MONTH", calendar="m12") == [1]
    assert ts.as_timeframe(["d032"], "MONTH", calendar="d365", year=2021) == [2]
    assert ts.as_timeframe(when, "WDAY", week_start=1) == [1]
    assert ts.as_timeframe([5], "HOUR", "token", calendar="s4_hp3") == ["NIGHT"]


def test_extra_keywords_of_calendar_are_metadata():
    cal = ts.calendar("m12", note="x", source_file="a.csv")
    assert cal.meta["note"] == "x" and cal.meta["source_file"] == "a.csv"
    assert "metadata" in ts.calendar.__doc__ and "meta" in ts.calendar.__doc__


def test_clear_functions_take_the_r_argument_and_name():
    ts.register_calendar_rule("load", "sum")
    ts.register_calendar_rule("price", "mean")
    ts.clear_calendar_rules(param="load")
    assert ts.get_calendar_rule("load") is None and ts.get_calendar_rule("price")
    ts.clear_calendar_rules(name="price")
    assert ts.get_calendar_rule("price") is None
    ts.register_calendar_conversion("a", "b", lambda *a, **k: None)
    ts.register_calendar_conversion("a", "c", lambda *a, **k: None)
    ts.clear_calendar_conversions(key="a->b")
    assert ts.list_calendar_conversions()["key"].to_pylist() == ["a->c"]
    ts.clear_calendar_conversions(name=["a->c"])
    assert ts.list_calendar_conversions().num_rows == 0
    with pytest.raises(NestedScalesError, match="not both"):
        ts.clear_calendar_rules("load", name="load")
    with pytest.raises(NestedScalesError, match="not both"):
        ts.clear_calendar_conversions("a->b", name="a->b")


def test_messages_name_the_arguments():
    m12 = ts.calendar("m12")
    d = pa.table({"timeslice": ts.calendar_timeslices(m12), "v": [1.0] * 12})
    with pytest.raises(NestedScalesError, match="^`x` must be a Calendar object$"):
        ts.calendar_timeslices("m12")
    with pytest.raises(NestedScalesError, match="^`x` must be a Calendar object$"):
        ts.filter_calendar("m12", "MONTH", "m01")
    with pytest.raises(NestedScalesError, match="^`calendar` must be a Calendar"):
        ts.calendar_source("m12")
    with pytest.raises(NestedScalesError, match="^`target` must be "):
        ts.calendar_children(ts.calendar("m12_h24"), "MONTH", "m02", target="XX")
    with pytest.raises(NestedScalesError,
                       match="^no numeric value columns found in `data`"):
        ts.recast_calendar(d.select(["timeslice"]), m12, "MONTH", 2021)
    with pytest.raises(NestedScalesError, match=r"^value column\(s\) not in `data`"):
        ts.recast_calendar(d, m12, "MONTH", 2021, values="w", rule="sum")
    with pytest.raises(NestedScalesError, match="^`data` uses reserved column"):
        ts.recast_calendar(d.append_column(".ts_w", d["v"]), m12, "MONTH", 2021,
                           rule="sum")


# What is shared -----------------------------------------------------------------


def test_metadata_cannot_be_changed_in_place():
    cal = ts.calendar("fy04_q4_h24")
    for change in (lambda: cal.meta.update(name="x"),
                   lambda: cal.meta["year_start"].update(month=7),
                   lambda: cal.meta["year_start"].__setitem__("month", 7),
                   lambda: cal.meta["tokens"].pop("HOUR"),
                   lambda: cal.meta["units"].clear(),
                   lambda: cal.members.__setitem__("HOUR", ())):
        with pytest.raises(TypeError, match="read-only"):
            change()
    assert cal.meta["year_start"] == {"month": 4, "day": 1}
    # copies are plain and free
    ys = dict(cal.meta["year_start"])
    ys["month"] = 7
    assert cal.meta["year_start"]["month"] == 4
    assert cal == ts.calendar("fy04_q4_h24")
    # the engine's rebuilds keep the protection
    for other in (ts.prune_calendar(cal, "QUARTER"), cal["QUARTER", "Q1"],
                  ns.filter_scale(cal, "QUARTER", "Q1")):
        with pytest.raises(TypeError, match="read-only"):
            other.meta["year_start"]["month"] = 7
        with pytest.raises(TypeError, match="read-only"):
            other.meta["tokens"]["QUARTER"] = "x"


def test_the_source_of_a_subset_cannot_poison_the_catalog():
    sub = ts.filter_calendar(ts.calendar("fy04_q4_h24"), "QUARTER", "Q1")
    src = ts.calendar_source(sub)
    with pytest.raises(TypeError, match="read-only"):
        src.meta["year_start"]["month"] = 7
    with pytest.raises(TypeError, match="read-only"):
        src.meta["tokens"]["HOUR"] = "h168"
    assert ts.calendar_source(sub) == ts.calendar("fy04_q4_h24")
    again = ts.filter_calendar(ts.calendar("fy04_q4_h24"), "QUARTER", "Q2")
    assert set(ts.calendar_source(again, record=True)) == {"name", "id"}
    summary = ts.calendar_summary(src)
    with pytest.raises(TypeError, match="read-only"):
        summary.year_start["month"] = 7


def test_filter_that_keeps_everything_returns_a_new_object():
    cal = ts.calendar("m12_h24")
    kept = ts.filter_calendar(cal, "MONTH", list(cal.members["MONTH"]))
    assert kept == cal and kept is not cal
    assert kept.meta["name"] == "m12_h24" and "coverage" not in kept.meta


def test_token_definitions_are_copies():
    entry = ts.get_calendar_token("h24")
    entry["timeframe"] = "MINUTE"
    entry.pop("unit")
    assert ts.get_calendar_token("h24")["timeframe"] == "HOUR"
    assert ts.get_calendar_token("h24")["unit"] == 1.0
    assert ts.calendar("d365_h24").timeframes == ("YDAY", "HOUR")


def test_hash_agrees_with_equality():
    a, b = ts.calendar("m12_h24"), ts.calendar("m12_h24")
    assert a == b and hash(a) == hash(b)
    assert {a: 1}[b] == 1 and len({a, b, ts.calendar("m12")}) == 2
    sub_a = ts.filter_calendar(a, "MONTH", "m01")
    sub_b = b["MONTH", "m01"]
    assert sub_a == sub_b and hash(sub_a) == hash(sub_b)
    # equal ids, unequal calendars: the hash may collide, equality tells
    other = ts.calendar("m12_h24", desc="another description")
    assert other != a and len({a, other}) == 2
    assert hash(ts.calendar("m12")) != hash(ts.calendar("q4"))


# Warnings -----------------------------------------------------------------------


def test_warnings_point_at_the_caller():
    cal = ts.calendar("s4_hp3")
    when = [dt.datetime(2021, 1, 15, 21, tzinfo=UTC)]
    calls = (lambda: ts.as_timeframe(when, "HOURTYPE"),
             lambda: ts.as_timeframe(when, "HOURTYPE", format="token"),
             lambda: ts.as_timeframe(["WIN_PEAK"], "HOURTYPE", calendar=cal),
             lambda: ts.as_timeframe([18], "HOURTYPE", format="token"))
    for call in calls:
        with warnings.catch_warnings(record=True) as rec:
            warnings.simplefilter("always")
            call()
        assert [w.category for w in rec] == [DeprecationWarning]
        assert rec[0].filename == __file__
    m12 = ts.calendar("m12")
    d = pa.table({"timeslice": ["m01", "zz"], "v": [1.0, 2.0]})
    q = pa.table({"timeslice": ts.calendar_timeslices(m12)[:11], "v": [1.0] * 11})
    for call in (lambda: ts.join_calendar(d, m12),
                 lambda: ts.recast_to_datetime(d, m12, year=2021, rule="sum"),
                 lambda: ts.recast_calendar(q, m12, ts.calendar("q4"), 2021,
                                            rule="sum")):
        with warnings.catch_warnings(record=True) as rec:
            warnings.simplefilter("always")
            call()
        assert rec and all(w.filename == __file__ for w in rec)


# The object protocol ------------------------------------------------------------


def test_repr_str_and_len():
    cal = ts.calendar("m12_h24", desc="months and hours")
    assert repr(cal) == "<Calendar 'm12_h24' [MONTH/HOUR] leaf=288>"
    unnamed = ts.calendar_from_leaftable(pa.table({"P": ["a"], "share": [1.0]}), "P")
    assert repr(unnamed) == "<Calendar [P] leaf=1>"
    lines = str(cal).splitlines()
    assert lines[:2] == ["Calendar: m12_h24", "Description: months and hours"]
    assert all(line == line.rstrip() for line in lines)
    assert str(unnamed).splitlines()[0] == "Calendar: <unnamed>"
    assert len(cal) == 288 == len(ts.calendar_timeslices(cal))
    assert len(cal["MONTH", "m01"]) == 24 and bool(cal)


def test_a_calendar_is_not_a_container():
    cal = ts.calendar("m12")
    with pytest.raises(TypeError, match="not iterable"):
        list(cal)
    with pytest.raises(TypeError, match="not iterable"):
        for _ in cal:
            pass
    with pytest.raises(TypeError, match="not a container|not iterable"):
        assert "m01" in cal
    with pytest.raises(NestedScalesError, match="subset a calendar as"):
        cal[0]
    assert "calendar_timeslices" in ts.Calendar.__doc__


# Speed --------------------------------------------------------------------------


def test_calendar_layout_is_linear_in_the_leaves():
    # 24 s and 45 s when the labels were read again for every row; a
    # hundredth of a second since, so the bound is far from both
    for name in ("d365_h24", "m12_md365_h24"):
        cal = ts.calendar(name)
        start = time.perf_counter()
        out = ts.calendar_layout(cal)
        assert time.perf_counter() - start < 5.0, name
        assert out.num_rows > 9000
    hours = ts.calendar_layout(ts.calendar("m12_h24"), annual=False)
    assert hours.filter(pa.compute.equal(hours["timeframe"], "HOUR"))[
        "label"].to_pylist()[:3] == ["h00", "h01", "h02"]
