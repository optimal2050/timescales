"""What the R goldens do not reach: the layout and the validator rules, the
units, hour blocks, timeslices left out, subsets and their source, earlier
stored forms, and the hooks of the shared engine."""
import datetime as dt
import json
import warnings

import nestedscales as ns
import pyarrow as pa
import pytest
from nestedscales import NestedScalesError

import timescales as ts
from timescales.members import token_labels

UTC = dt.timezone.utc


@pytest.fixture(autouse=True)
def _clean():
    ts.clear_calendar_maps(registry=True)
    yield
    ts.clear_calendar_maps(registry=True)


def with_weight(cal, weight):
    lt = cal.leaftable
    lt = lt.set_column(lt.column_names.index("weight"), "weight",
                       pa.array(weight, pa.float64()))
    return ts.Calendar(leaftable=lt, timeframes=cal.timeframes, members=cal.members,
                       meta=cal.meta)


def left_out(name="s4_h24", timeframe="SEASON", keep=("WIN",)):
    cal = ts.calendar(name)
    lt = cal.leaftable
    return with_weight(cal, [w if m in keep else 0.0 for w, m in zip(
        lt["weight"].to_pylist(), lt[timeframe].to_pylist(), strict=True)])


# Layout --------------------------------------------------------------------------


def test_members_are_nested_and_the_finest_timeframe_is_the_leaf_column():
    cal = ts.calendar("m12_h24")
    lt = cal.leaftable
    assert lt.column_names == ["MONTH", "HOUR", "share", "width", "weight", "total"]
    assert cal.leaf == "HOUR" and ns.scale_leaf_column(cal) == "HOUR"
    assert lt["HOUR"].to_pylist()[:2] == ["m01_h00", "m01_h01"]
    assert len(cal.members["HOUR"]) == 288 and cal.members["MONTH"][0] == "m01"
    assert ts.calendar_timeslices(cal) == lt["HOUR"].to_pylist()
    assert token_labels(cal, "HOUR")[:2] == ["h00", "h01"]
    assert cal.meta["weights"] == ("total",) and cal.meta["default_weight"] == "total"
    assert cal.meta["units"] == {"HOUR": 1.0}
    assert lt["share"][0].as_py() == 1 / 8760 and lt["weight"][0].as_py() == 31
    assert sum(lt["total"].to_pylist()) == pytest.approx(1)


def test_bare_labels_are_composed_into_members():
    df = {"Q": ["Q1", "Q2", "Q1", "Q2"], "H": ["a", "a", "b", "b"],
          "share": [0.25] * 4}
    cal = ts.calendar_from_leaftable(df, timeframes=["Q", "H"])
    assert cal.leaftable["H"].to_pylist() == ["Q1_a", "Q1_b", "Q2_a", "Q2_b"]
    assert cal.members == {"Q": ("Q1", "Q2"), "H": ("Q1_a", "Q1_b", "Q2_a", "Q2_b")}
    given = ts.calendar_from_leaftable(df, timeframes=["Q", "H"], row_order="given")
    assert given.leaftable["H"].to_pylist() == ["Q1_a", "Q2_a", "Q1_b", "Q2_b"]
    # a table of members is taken as given; one read as labels on request
    nested = {"Q": ["Q1", "Q1"], "H": ["x", "y"], "share": [0.5, 0.5]}
    assert ts.calendar_from_leaftable(nested, ["Q", "H"]).members["H"] == ("x", "y")
    bare = ts.calendar_from_leaftable(nested, ["Q", "H"], layout="bare")
    assert bare.members["H"] == ("Q1_x", "Q1_y")
    with pytest.raises(NestedScalesError, match="takes no `timeslice` column"):
        ts.calendar_from_leaftable({**nested, "timeslice": ["a", "b"]}, ["Q", "H"],
                                   layout="nested")
    with pytest.raises(NestedScalesError, match="must be unique and not missing"):
        ts.calendar_from_leaftable({**nested, "timeslice": ["a", "a"]}, ["Q", "H"])
    with pytest.raises(NestedScalesError, match="`layout` should be one of"):
        ts.calendar_from_leaftable(nested, ["Q", "H"], layout="wide")


def test_leaf_ids_that_are_not_the_path_keep_their_labels():
    df = {"MONTH": ["m01", "m01", "m02", "m02"], "HOUR": ["h00", "h01", "h00", "h01"],
          "timeslice": ["s1", "s2", "s3", "s4"],
          "share": [1 / 8760] * 4, "weight": [31.0, 31.0, 28.0, 28.0]}
    cal = ts.calendar_from_leaftable(df, ["MONTH", "HOUR"], year_fraction=118 / 8760,
                                     name="named")
    assert ts.calendar_timeslices(cal) == ["s1", "s2", "s3", "s4"]
    assert cal.meta["member_labels"] == {"HOUR": {"s1": "h00", "s2": "h01",
                                                  "s3": "h00", "s4": "h01"}}
    assert token_labels(cal, "HOUR") == ["h00", "h01", "h00", "h01"]
    assert ts.tsl2hour(["s2", "s3"], cal) == [1, 0]
    when = [dt.datetime(2021, 2, 1, 1, tzinfo=UTC)]
    assert ts.datetime_to_timeslice(when, cal) == ["s4"]
    assert ts.filter_calendar(cal, "HOUR", token="h01").leaftable.num_rows == 2
    assert "member_labels" not in ts.prune_calendar(cal, "MONTH").meta


# The validator rules -------------------------------------------------------------


def test_validator_rules_on_the_lengths():
    cal = ts.calendar("m12")
    with pytest.raises(NestedScalesError, match="`leaftable\\$weight` must be >= 0 "
                       "\\(0 leaves a timeslice out\\); not so for "
                       "timeslice\\(s\\): m01"):
        with_weight(cal, [-1.0] + [1.0] * 11)
    lt = cal.leaftable
    bad = lt.set_column(lt.column_names.index("width"), "width",
                        pa.array([0.0] + [1.0] * 11))
    with pytest.raises(NestedScalesError, match="`leaftable\\$width` must be > 0"):
        ts.Calendar(bad, cal.timeframes, cal.members, cal.meta)
    with pytest.raises(NestedScalesError, match="must equal `meta\\$year_fraction`"):
        ts.Calendar(lt, cal.timeframes, cal.members, {**cal.meta,
                                                      "year_fraction": 0.5})
    with pytest.raises(NestedScalesError, match="`meta\\$units` names timeframes the "
                                                "calendar does not hold: HOUR"):
        ts.Calendar(lt, cal.timeframes, cal.members, {**cal.meta,
                                                      "units": {"HOUR": 1.0}})
    with pytest.raises(NestedScalesError, match="must be positive numbers"):
        ts.Calendar(lt, cal.timeframes, cal.members, {**cal.meta,
                                                      "units": {"MONTH": -1.0}})
    with pytest.raises(NestedScalesError, match="reserved names slice, timeslice, "
                                                "share, width, weight, total"):
        ts.calendar_from_leaftable({"total": ["a", "b"], "share": [0.5, 0.5]},
                                   ["total"])
    # all timeslices left out: the engine refuses a weight that sums to zero
    with pytest.raises(NestedScalesError, match="sums to zero"):
        with_weight(cal, [0.0] * 12)


def test_an_hour_is_one_hour_long():
    h = ts.calendar("m12_h24")
    lt = h.leaftable
    # the days of the month put into the share of HOUR are not valid
    share = [t for t in lt["total"].to_pylist()]
    old = lt.set_column(lt.column_names.index("share"), "share", pa.array(share))
    old = old.set_column(old.column_names.index("weight"), "weight",
                         pa.array([1.0] * 288))
    with pytest.raises(NestedScalesError, match="the share of a timeslice of timeframe "
                       "`HOUR` must be one unit of it: 1 hour\\(s\\) of the year"):
        ts.Calendar(old, h.timeframes, h.members, h.meta)
    # the earlier `weight` in hours beside `share` is rejected as well
    with pytest.raises(NestedScalesError, match="must equal `meta\\$year_fraction`"):
        ts.calendar_from_leaftable(
            {"MONTH": list(ts.calendar("m12").members["MONTH"]),
             "share": ts.calendar("m12").leaftable["share"].to_pylist(),
             "weight": [s * 8760 for s in
                        ts.calendar("m12").leaftable["share"].to_pylist()]},
            ["MONTH"])


def test_units_state_the_same_calendar_two_ways():
    months = list(ts.calendar("m12").members["MONTH"])
    days = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    own = ts.calendar_from_leaftable(
        {"MONTH": months, "share": [d / 365 for d in days]}, ["MONTH"], name="a")
    hourly = ts.calendar_from_leaftable(
        {"MONTH": months, "share": [1 / 8760] * 12,
         "width": [24.0 * d for d in days]}, ["MONTH"], name="a",
        units={"MONTH": 1})
    assert hourly.meta["units"] == {"MONTH": 1.0}
    assert hourly.leaftable["total"].to_pylist() == pytest.approx(
        own.leaftable["total"].to_pylist())
    # the units do not enter the identity
    assert ts.calendar_id(own) == ts.calendar_id(hourly)
    w = ts.calendar_width(hourly)
    assert w.column_names == ["MONTH", "unit_hours", "width", "weight", "hours"]
    assert w["unit_hours"].to_pylist() == [1.0] * 12
    assert w["hours"].to_pylist() == pytest.approx([24.0 * d for d in days])
    assert ts.calendar_width(own)["unit_hours"].to_pylist() == pytest.approx(
        [24.0 * d for d in days])
    assert "unit: 1 h" in str(hourly)


def test_token_with_a_unit():
    ts.register_calendar_token(
        "hh2", "HOUR", lambda: {"label": ["am", "pm"], "share": [0.5, 0.5]}, unit=1)
    try:
        assert ts.get_calendar_token("hh2")["unit"] == 1.0
        cal = ts.calendar_build("s4", "hh2")
        row = cal.leaftable.slice(0, 1).to_pylist()[0]
        # no cycle is declared: the unit is the width and the rest the weight
        assert row["share"] == 1 / 8760 and row["width"] == 1
        assert row["weight"] == pytest.approx(90 * 12)
        with pytest.raises(NestedScalesError, match="single positive number"):
            ts.register_calendar_token(
                "bad", "HOUR", lambda: {"label": ["a"], "share": [1.0]}, unit=0)
    finally:
        from timescales.tokens import _TOKEN_REGISTRY

        _TOKEN_REGISTRY.pop("hh2", None)


# Hours ---------------------------------------------------------------------------


def test_hour_blocks_are_timeslices_of_hour():
    assert "HOURTYPE" not in ts.CORE_TIMEFRAMES and "DAYHOUR" not in ts.CORE_TIMEFRAMES
    assert ts.get_calendar_token("hp3")["timeframe"] == "HOUR"
    cal = ts.calendar("hp3")
    assert cal.timeframes == ("HOUR",) and cal.members["HOUR"] == ("DAY", "PEAK",
                                                                    "NIGHT")
    lt = cal.leaftable
    assert lt["width"].to_pylist() == [11.0, 4.0, 9.0]
    assert lt["weight"].to_pylist() == [365.0] * 3
    assert lt["share"].to_pylist() == [1 / 8760] * 3
    assert cal.meta["coverage_class"] == "averaged"
    hours = [dt.datetime(2021, 1, 15, h, tzinfo=UTC) for h in (5, 6, 16, 17, 20, 21)]
    assert ts.datetime_to_timeslice(hours, cal) == [
        "NIGHT", "DAY", "DAY", "PEAK", "PEAK", "NIGHT"]
    # the default grid of a calendar of blocks is hourly
    grid = ts.expand_calendar(cal, 2021)
    assert grid.num_rows == 8760
    counts = {}
    for v in grid["timeslice"].to_pylist():
        counts[v] = counts.get(v, 0) + 1
    assert counts == {"DAY": 11 * 365, "PEAK": 4 * 365, "NIGHT": 9 * 365}
    assert ts.calendar_next(cal)["next_timeslice"].to_pylist() == [
        "PEAK", "NIGHT", "DAY"]
    assert ts.calendar_next(cal, wrap=False)["next_timeslice"].to_pylist() == [
        "PEAK", "NIGHT", None]


def test_hour_of_day_functions_on_blocks():
    cal = ts.calendar("s4_hp3")
    assert ts.hour2HOUR([0, 6, 17, 21, 24], cal) == ["NIGHT", "DAY", "PEAK", "NIGHT",
                                                     None]
    with pytest.raises(NestedScalesError, match="blocks of several hours"):
        ts.tsl2hour(["WIN_DAY"], cal)
    with warnings.catch_warnings(record=True) as rec:
        warnings.simplefilter("always")
        when = [dt.datetime(2021, 1, 15, 21, tzinfo=UTC)]
        assert ts.as_timeframe(when, "HOURTYPE", format="token") == ["NIGHT"]
        assert ts.as_timeframe(when, "HOURTYPE") == [3]
        assert ts.as_timeframe(["WIN_PEAK"], "HOURTYPE", calendar=cal,
                               format="token") == ["PEAK"]
        assert ts.as_timeframe(["m01_h18"], "HOURTYPE", calendar="m12_h24",
                               format="token") == ["PEAK"]
    assert rec and all(issubclass(w.category, DeprecationWarning) for w in rec)
    with pytest.raises(NestedScalesError, match='unsupported timeframe: "DAYHOUR"'):
        ts.as_timeframe([1, 2], "DAYHOUR", format="token")


# Timeslices left out -------------------------------------------------------------


def test_a_timeslice_of_weight_zero_is_left_out():
    cal = left_out()
    assert cal.leaftable.num_rows == 96 and cal.meta["year_fraction"] == 1.0
    assert ts.calendar_coverage(cal) == {"total": pytest.approx(90 / 365)}
    sm = ts.calendar_summary(cal)
    assert sm.n_left_out == 72 and sm.sampled
    assert "left out:       72 of 96 timeslices (weight 0)" in str(sm)
    share = ts.calendar_share(cal, "SEASON")
    assert share["share"].to_pylist() == pytest.approx([1.0, 0.0, 0.0, 0.0])
    # datetimes still match a timeslice that is left out
    assert ts.datetime_to_timeslice([dt.datetime(2021, 7, 1, 5, tzinfo=UTC)],
                                    cal) == ["SUM_h05"]
    # the calendar keeps its identity: the lengths do not enter it
    assert ts.calendar_id(cal) == ts.calendar_id(ts.calendar("s4_h24"))


def test_the_crosswalk_skips_what_is_left_out_and_is_cached_by_the_masses():
    full, part, q4 = ts.calendar("s4_h24"), left_out(), ts.calendar("q4")
    m_full = ts.calendar_map_between(full, q4, 2021)
    m_part = ts.calendar_map_between(part, q4, 2021)
    assert part.meta["name"] == full.meta["name"]
    assert {v[:3] for v in m_part["s4_h24"].to_pylist()} == {"WIN"}
    assert m_full.num_rows > m_part.num_rows
    assert sum(m_part["w"].to_pylist()) == pytest.approx(90 / 365)
    assert ts.calendar_map_between(full, q4, 2021) is m_full
    # a merged timeslice whose finer timeslices are all left out keeps weight 0
    p = ts.prune_calendar(part, "SEASON")
    assert p.leaftable["weight"].to_pylist() == [1.0, 0.0, 0.0, 0.0]
    assert p.meta["year_fraction"] == 1.0
    lay = ts.calendar_layout(part)
    assert lay["xmax"].to_pylist()[0] == pytest.approx(1.0)
    assert lay.column_names[:3] == ["timeframe", "label", "timeslice"]


def test_recast_takes_a_rule_per_column():
    m12 = ts.calendar("m12")
    d = pa.table({"timeslice": ts.calendar_timeslices(m12),
                  "e": [1.0] * 12, "p": [2.0] * 12})
    out = ts.recast_calendar(d, m12, ts.calendar("q4"), 2021,
                             rule={"e": "sum", "p": "mean"})
    assert out["e"].to_pylist() == [3.0] * 4 and out["p"].to_pylist() == [2.0] * 4
    ts.register_calendar_rule("p", "mean")
    try:
        out2 = ts.recast_calendar(d, m12, ts.calendar("q4"), 2021, rule={"e": "sum"})
        assert out2.equals(out)
        with pytest.raises(NestedScalesError, match="no aggregation rule for value "
                                                    "column\\(s\\): e;"):
            ts.recast_calendar(d, m12, ts.calendar("q4"), 2021)
        with pytest.raises(NestedScalesError, match="not value columns: zz"):
            ts.recast_calendar(d, m12, ts.calendar("q4"), 2021, rule={"zz": "sum"})
    finally:
        ts.clear_calendar_rules()
    assert not hasattr(ts, "recast_to_timebase")
    assert not hasattr(ts, "recast_from_timebase")


# Subsets and their source --------------------------------------------------------


def test_a_subset_is_sampled_and_records_its_source():
    full = ts.calendar("m12_h24")
    sub = ts.filter_calendar(full, "MONTH", ["m01", "m02"])
    assert sub.meta["coverage_class"] == "sampled"
    assert sub.meta["coverage"] == {"total": pytest.approx(59 / 365)}
    assert sub.meta["parent_totals"] == {"total": pytest.approx(1.0)}
    assert sub.meta["sampled_from"] == {"name": "m12_h24",
                                        "id": ts.calendar_id(full)}
    assert ts.calendar_source(sub) == full
    assert ts.calendar_source(sub, record=True) == sub.meta["sampled_from"]
    assert ts.calendar_source(full) is None
    assert ts.calendar_coverage(sub, weight="share") == pytest.approx(59 / 365)
    with pytest.raises(NestedScalesError, match='unknown weight `hours`; use "total"'):
        ts.calendar_coverage(sub, weight="hours")
    # a subset of a subset keeps the first record and the root parent
    one = sub["HOUR", "m01_h00"]
    assert one.meta["sampled_from"] == sub.meta["sampled_from"]
    assert one.meta["parent_name"] == "m12_h24"
    assert one.meta["coverage"]["total"] == pytest.approx(31 / 8760)
    by_token = ts.filter_calendar(full, "HOUR", token=["h12", "h00"])
    assert by_token.meta["name"] == "m12_h24[HOUR:h00+h12]"
    assert by_token.leaftable.num_rows == 24
    assert "Sampled from: m12_h24 (288 leaf timeslices)" in str(sub)
    assert "class:          sampled" in str(ts.calendar_summary(sub))
    with pytest.raises(NestedScalesError,
                       match="pass `timeslice` or `token`, not both"):
        ts.filter_calendar(full, "HOUR", "m01_h00", token="h00")
    with pytest.raises(NestedScalesError, match="one of `timeslice` or `token`"):
        ts.filter_calendar(full, "HOUR")


def test_a_source_the_catalog_does_not_reproduce_is_held():
    # a catalog design built with another fraction is not the catalog's
    half = ts.calendar("m12", year_fraction=0.5)
    sub = ts.filter_calendar(half, "MONTH", "m01")
    rec = sub.meta["sampled_from"]
    assert rec["name"] == "m12" and rec["calendar"] == half
    assert ts.calendar_source(sub) == half
    assert ts.calendar_source(sub, record=True) == {"name": "m12",
                                                    "id": ts.calendar_id(half)}
    # the timeslices of a subset are dated against its source
    days = ts.filter_calendar(ts.calendar("d365_h24"), "YDAY", ["d015", "d105"])
    got = ts.tsl2dtm(["d105_h00"], days, 2021).to_pylist()
    assert got == [dt.datetime(2021, 4, 15, tzinfo=UTC)]
    assert ts.tsl2month(["d105_h00"], days) == [4]


# Earlier stored forms ------------------------------------------------------------


def old_form(name, frames=None, coverage_class="representative"):
    """The stored form of the earlier layout: bare labels in the timeframe
    columns, a `timeslice` leaf column, the part of the year in `share` and
    hours in `weight`."""
    cal = ts.calendar(name)
    lt = cal.leaftable
    cols = {f: token_labels(cal, f) for f in cal.frames}
    cols["timeslice"] = ts.calendar_timeslices(cal)
    cols["share"] = lt["total"].to_pylist()
    cols["weight"] = [t * 8760 for t in cols["share"]]
    names = dict(zip(cal.frames, frames or cal.frames, strict=True))
    table = pa.table({names.get(k, k): v for k, v in cols.items()})
    meta = {k: v for k, v in cal.meta.items()
            if k not in ("units", "weights", "default_weight", "cycle")}
    meta.update(weights=("share", "weight"), default_weight="share",
                coverage_class=coverage_class,
                tokens={names[k]: v for k, v in cal.meta["tokens"].items()})
    members = {names[f]: list(dict.fromkeys(cols[f])) for f in cal.frames}
    return ns.NestedScale(leaftable=table, frames=[names[f] for f in cal.frames],
                          members=members, leaf="timeslice", meta=meta)


def test_upgrade_gives_the_present_form():
    for name in ("m12_h24", "m12_md365", "wd7_h24", "q4"):
        new = ts.calendar(name)
        up = ts.upgrade_calendar(old_form(name, coverage_class=new.meta[
            "coverage_class"].replace("averaged", "representative")))
        assert type(up) is ts.Calendar and up.leaf == new.leaf
        assert up.members == new.members
        assert up.leaftable.select(list(new.frames)).equals(
            new.leaftable.select(list(new.frames)))
        for c in ("share", "width", "weight", "total"):
            assert up.leaftable[c].to_pylist() == pytest.approx(
                new.leaftable[c].to_pylist(), rel=1e-12), (name, c)
        assert up.meta["coverage_class"] == new.meta["coverage_class"]
        assert up.meta.get("units") == new.meta.get("units")
        assert ts.calendar_id(up) == ts.calendar_id(new)
        # a current calendar is returned as it is
        assert ts.upgrade_calendar(up) is up
    with pytest.raises(NestedScalesError, match="must be a Calendar object"):
        ts.upgrade_calendar("m12")


def test_stored_hour_types_keep_their_earlier_blocks():
    cal = ts.calendar("s4_hp3")
    lt = cal.leaftable
    seasons = token_labels(cal, "SEASON")[::3]
    days = dict(zip(seasons, (90, 92, 92, 91), strict=True))
    hours = {"DAY": 12, "NIGHT": 8, "PEAK": 4}
    rows = [(s, b) for s in seasons for b in hours]
    table = pa.table({
        "SEASON": [s for s, _ in rows], "HOURTYPE": [b for _, b in rows],
        "timeslice": ["%s_%s" % r for r in rows],
        "share": [days[s] / 365 * hours[b] / 24 for s, b in rows],
        "weight": [days[s] * hours[b] * 1.0 for s, b in rows]})
    old = ns.NestedScale(
        leaftable=table, frames=["SEASON", "HOURTYPE"],
        members={"SEASON": seasons, "HOURTYPE": list(hours)}, leaf="timeslice",
        meta={"name": "s4_hp3", "year_fraction": 1.0,
              "tokens": {"SEASON": "s4", "HOURTYPE": "hp3"},
              "coverage_class": "representative"})
    up = ts.upgrade_calendar(old)
    assert up.timeframes == ("SEASON", "HOUR") and up.leaf == "HOUR"
    assert up.meta["tokens"] == {"SEASON": "s4", "HOUR": "hp3"}
    assert up.meta["coverage_class"] == "averaged"
    assert up.members["HOUR"][:3] == ("WIN_DAY", "WIN_NIGHT", "WIN_PEAK")
    first = up.leaftable.slice(0, 3).to_pydict()
    assert first["width"] == pytest.approx([12.0, 8.0, 4.0])
    assert first["weight"] == pytest.approx([90.0] * 3)
    assert first["share"] == pytest.approx([1 / 8760] * 3)
    assert up.meta["hour_blocks"]["DAY"] == (*range(6, 17), 21)
    # datetimes are matched by the stored blocks; a new design has hour 21
    # in NIGHT
    nine = [dt.datetime(2021, 1, 15, 21, tzinfo=UTC)]
    assert ts.datetime_to_timeslice(nine, up) == ["WIN_DAY"]
    assert ts.datetime_to_timeslice(nine, cal) == ["WIN_NIGHT"]
    assert ts.hour2HOUR([21], up) == ["DAY"]
    assert "hour_blocks" not in ts.prune_calendar(up, "SEASON").meta
    assert sum(up.leaftable["total"].to_pylist()) == pytest.approx(
        sum(lt["total"].to_pylist()))


def test_a_stored_subset_and_the_dayhour_name_are_converted():
    old = old_form("m12_h24", frames=["MONTH", "DAYHOUR"])
    keep = [i for i, m in enumerate(old.leaftable["MONTH"].to_pylist()) if m == "m01"]
    lt = old.leaftable.take(pa.array(keep))
    part = sum(lt["share"].to_pylist())
    sub = ns.NestedScale(
        leaftable=lt, frames=old.frames,
        members={"MONTH": ["m01"], "DAYHOUR": old.members["DAYHOUR"]},
        leaf="timeslice",
        meta={**old.meta, "name": "m12_h24[MONTH:m01]", "parent_name": "m12_h24",
              "year_fraction": part, "coverage": {"share": part, "weight": part},
              "parent_totals": {"share": 1.0, "weight": 8760.0}})
    up = ts.upgrade_calendar(sub)
    new = ts.filter_calendar(ts.calendar("m12_h24"), "MONTH", "m01")
    assert up.timeframes == ("MONTH", "HOUR")
    assert up.leaftable.select(["MONTH", "HOUR"]).equals(
        new.leaftable.select(["MONTH", "HOUR"]))
    assert up.meta["coverage"] == {"total": pytest.approx(31 / 365)}
    assert up.meta["parent_totals"] == {"total": 1.0}
    assert ts.calendar_id(up) == ts.calendar_id(new)
    # no record of the source was stored, so none is made up
    assert ts.calendar_source(up) is None
    assert ts.as_calendar(sub) == up


def test_member_tables_of_the_earlier_layout_are_rekeyed():
    old = old_form("m12_h24")
    attrs = pa.table({
        "frame": ["MONTH", "HOUR"], "member": ["m01", "h05"],
        "attribute": ["tariff", "tariff"], "kind": ["property", "property"],
        "value": [2.0, 2.0], "unit_of_measure": ["EUR", "EUR"],
        "source": ["test", "test"]})
    old = ns.scale_set_props(old, attributes=attrs)
    got = ts.upgrade_calendar(old).attributes
    assert got["member"].to_pylist() == ["m01", *["m%02d_h05" % i
                                                 for i in range(1, 13)]]
    assert got["frame"].to_pylist() == ["MONTH", *["HOUR"] * 12]


def test_a_definition_of_the_earlier_form_reads_as_a_current_calendar(tmp_path):
    old = old_form("m12_h24")
    lt = old.leaftable
    header = {
        "schema_version": 1, "class": "timescales::Calendar", "name": "m12_h24",
        "key": "timeslice", "frames": list(old.frames),
        "members": {k: list(v) for k, v in old.members.items()},
        "meta": {"name": "m12_h24", "year_fraction": 1,
                 "tokens": {"MONTH": "m12", "HOUR": "h24"},
                 "weights": ["share", "weight"], "default_weight": "share",
                 "coverage_class": "representative"},
        "meta_vectors": ["tokens"],
        "tables": {"leaftable": {"inline": {
            "columns": lt.to_pydict(),
            "types": {"MONTH": "string", "HOUR": "string", "timeslice": "string",
                      "share": "double", "weight": "double"}}}}}
    f = tmp_path / "old.json"
    f.write_text(json.dumps(header), encoding="utf-8")
    back = ns.read_scale(f)
    new = ts.calendar("m12_h24")
    assert type(back) is ts.Calendar
    assert back.leaftable.select(["MONTH", "HOUR"]).equals(
        new.leaftable.select(["MONTH", "HOUR"]))
    assert back.leaftable["weight"].to_pylist() == pytest.approx(
        new.leaftable["weight"].to_pylist())
    assert back.meta["coverage_class"] == "averaged"
    assert ts.calendar_id(back) == ts.calendar_id(new)


def test_functions_convert_an_earlier_form_on_entry():
    new = ts.calendar("q4_h24")
    old = ts.Calendar.__new__(ts.Calendar)
    raw = old_form("q4_h24")
    for k in ("leaftable", "frames", "members", "leaf", "meta", "attributes",
              "aliases", "labels"):
        object.__setattr__(old, k, getattr(raw, k))
    assert ts.calendar_timeslices(old) == ts.calendar_timeslices(new)
    assert ts.calendar_id(old) == ts.calendar_id(new)
    assert str(old).splitlines()[2] == "  - QUARTER (4) [token: q4]"
    assert ts.prune_calendar(old, "QUARTER").leaftable.equals(
        ts.prune_calendar(new, "QUARTER").leaftable)
    when = [dt.datetime(2021, 5, 1, 7, tzinfo=UTC)]
    assert ts.datetime_to_timeslice(when, old) == ["Q2_h07"]
    d = pa.table({"timeslice": ts.calendar_timeslices(new), "v": [1.0] * 96})
    assert ts.recast_calendar(d, old, "QUARTER", 2021, rule="sum").equals(
        ts.recast_calendar(d, new, "QUARTER", 2021, rule="sum"))


# The hooks of the shared engine --------------------------------------------------


def test_engine_subset_and_collapse_keep_a_calendar_valid():
    cal = ts.calendar("s4_hp3")
    win = ns.filter_scale(cal, "SEASON", "WIN")
    assert type(win) is ts.Calendar and win.leaf == "HOUR"
    assert win.meta["year_fraction"] == pytest.approx(90 / 365)
    assert win.meta["coverage_class"] == "sampled"
    assert win.meta["coverage"] == {"total": pytest.approx(90 / 365)}
    p = ns.prune_scale(cal, "SEASON")
    assert type(p) is ts.Calendar and p.leaf == "SEASON"
    assert p.leaftable.column_names == ["SEASON", "share", "width", "weight", "total"]
    assert p.meta["tokens"] == {"SEASON": "s4"} and "units" not in p.meta
    assert p.leaftable["total"].to_pylist() == pytest.approx(
        ts.prune_calendar(cal, "SEASON").leaftable["total"].to_pylist())
    with pytest.raises(NestedScalesError, match="use prune_calendar\\(\\)"):
        ns.prune_scale(left_out(), "SEASON")
    assert ns.scale_vocab(cal)["leaves"] == "leaf timeslices"
    assert "timescales::Calendar" in ns.list_scale_classes()


def test_identity_and_tree():
    cal = ts.calendar("s4_hp3")
    assert ts.calendar_id(cal) == ns.scale_id(cal)
    assert ts.calendar_id(cal).startswith("s4_hp3@")
    tree = ts.calendar_tree(cal)
    rows = {(r["parent"], r["part"]): r for r in tree.table.to_pylist()}
    assert rows[("leaftable", "HOUR")]["kind"] == "leaf column"
    assert rows[("leaftable", "total")]["kind"] == "weight"
    assert rows[("leaftable", "share")]["note"] == (
        "one unit of HOUR (1 h), as a fraction of the year")
    assert rows[("leaftable", "weight")]["note"] == (
        "times the timeslice repeats; 0 leaves it out")
    assert ("", "timeframes") in rows
    note = dict(ts.calendar_tree(ts.calendar("m12")).table.to_pylist()[1])
    assert note["part"] == "MONTH"


def test_join_attaches_members_tokens_and_lengths():
    cal = ts.calendar("m12_h24")
    d = pa.table({"timeslice": ["m02_h05", "m01_h00"], "v": [1.0, 2.0]})
    out = ts.join_calendar(d, cal, timeframes=True, tokens=True, meta=True,
                           as_factor=False)
    assert out.column_names == [
        "timeslice", "v", "m12_h24.MONTH", "m12_h24.HOUR", "m12_h24.token.MONTH",
        "m12_h24.token.HOUR", "m12_h24.share", "m12_h24.width", "m12_h24.weight",
        "m12_h24.total", "m12_h24"]
    assert out["m12_h24.HOUR"].to_pylist() == ["m02_h05", "m01_h00"]
    assert out["m12_h24.token.HOUR"].to_pylist() == ["h05", "h00"]
    assert out["m12_h24.weight"].to_pylist() == [28.0, 31.0]
    fac = ts.join_calendar(d, cal, timeframes="HOUR", tokens=True)
    assert fac["m12_h24.token.HOUR"].type.equals(pa.dictionary(pa.int32(),
                                                               pa.string()))
    assert fac["m12_h24.token.HOUR"].to_pylist() == ["h05", "h00"]
