# timescales (Python)

Python binding of the R package
[timescales](https://github.com/optimal2050/timescales): calendars and
timeslices for modeling, built on
[nestedscales](https://github.com/optimal2050/nestedscales). A calendar is a
nested partition of a model year (months, days, hours, weeks, seasons, fiscal
years, hours of an average day, blocks of hours); data is converted between
calendars through the datetime grid of a year. This binding follows the R
package at version 0.8.0 and needs the nestedscales binding at 0.3.0.

```python
import pyarrow as pa
import timescales as ts

m12, q4 = ts.calendar("m12"), ts.calendar("q4")
d = pa.table({"timeslice": ts.calendar_timeslices(m12),
              "energy": [float(i) for i in range(1, 13)]})
ts.recast_calendar(d, m12, q4, year=2021, rule="sum")

cal = ts.calendar("d365_h24")
ts.datetime_to_timeslice(ts.base_calendar(2021)["datetime"][:3], cal)
ts.tsl2month(["d032_h00"], cal)
ts.calendar_id(cal)          # "d365_h24@bdfea512", the same string as in R
```

## Timeframes, timeslices, leaves

A *timeframe* is one level of a calendar and a *timeslice* a member of any
timeframe. The members of a timeframe are the nodes of the hierarchy: `m01`
at `MONTH`, `m01_h00` at `HOUR`, so `HOUR` of `m12_h24` has 288 members. A
*leaf* is a timeslice of the finest timeframe and one row of the leaftable;
the finest timeframe is the leaf column, and there is no separate
`timeslice` column. The label a token gives a member inside its parent
(`h00`) is not stored: it is read off the member name where needed. "Unit"
means a unit of measure only.

A member is selected by name or by token label:

```python
m = ts.calendar("m12_h24")
ts.filter_calendar(m, "HOUR", timeslice=["m01_h00", "m07_h12"])   # two members
ts.filter_calendar(m, "HOUR", token=["h00", "h12"])               # 24 members
ts.calendar_parents(m, "HOUR", token="h05")
```

`calendar_from_leaftable()` takes a table of members, or one of bare labels
(`layout="bare"`, or detected), which it composes into members.

## Share, width, weight

Three numbers state the length of a leaf timeslice, and `total` is their
product, the part of the year the timeslice stands for:

| timeslice | share | width | weight |
|---|---|---|---|
| a dated hour (`d365_h24`) | 1 hour | 1 | 1 |
| an hour of an average day (`WIN_h12` of `s4_h24`) | 1 hour | 1 | 90 |
| a block of hours (`WIN_DAY` of `s4_hp3`) | 1 hour | 11 | 90 |
| a weekday (`MON` of `wd7`) | 1 day | 1 | 52.14 |
| a month (`m01` of `m12`) | 31 days | 1 | 1 |

`share` is one unit of the timeslice's timeframe as a fraction of the year,
`width` the length of the timeslice in those units and `weight` the number
of times it repeats. `total` sums to `meta["year_fraction"]` and is the one
weight the shared engine works with. The unit of a timeframe may be declared
in `meta["units"]` (hours, by timeframe); `HOUR` always has the unit of one
hour. `calendar_width()` returns the unit in hours, the width, the weight
and their product per leaf.

A weight of 0 leaves a timeslice out while the calendar keeps its row:
coverage, shares, crosswalks and recasts pass it by, and datetimes still
match it.

## Hours

`HOUR` is the only hour timeframe. An hour of an average day is an `HOUR`
whose weight is the days it stands for. The hour types of the token `hp3`
are timeslices of `HOUR` several hours wide, in this order: `DAY` h06-h16
(11 hours), `PEAK` h17-h20 (4), `NIGHT` h21-h05 (9). The default grid step
of a calendar of blocks is the hour. `tsl2hour()` is an error for a block,
`hour2HOUR()` gives the block an hour falls in, and
`as_timeframe(x, "HOURTYPE")` still answers and is deprecated. A calendar
stored with earlier blocks keeps them in `meta["hour_blocks"]`.

## Subsets, sources, identity

A subset made by `filter_calendar()` or `x[timeframe, timeslice]` has the
coverage class `sampled` and records the calendar it was taken from in
`meta["sampled_from"]`: the name and the `calendar_id()`, and the calendar
itself only when the catalog does not reproduce it. `calendar_source()`
returns the source. `calendar_coverage()` is one figure, `{"total": ...}`.
The catalog classes are `complete`, `truncated` and `averaged`.

`calendar_id()` is the name and a hash of the structure, identical in R and
Python; `calendar_tree()` lists the parts of a calendar and marks each
`fixed`, `derived` or `mutable`.

## Definition files and earlier forms

`nestedscales.write_scale()` and `read_scale()` exchange a calendar with R
as a schema-2 definition file; `read_scale()` returns a `Calendar`.
`upgrade_calendar()` converts every earlier stored form (bare labels with a
`timeslice` column, the timeframes `DAYHOUR` and `HOURTYPE`, a leaftable
that kept the part of the year in `share` and hours in `weight`, the class
`representative`), and so do the functions of the package on entry and
`read_scale()` on a definition written in such a form. `as_calendar()`
restores a Calendar from a scale reopened with
`nestedscales.open_scale_dataset()`.

## Scope

Ported: tokens and the 43-design catalog, `calendar()` /
`calendar_build()` / `calendar_from_leaftable()`, navigation and queries
(`calendar_next()`, `calendar_width()`, `calendar_source()` included),
`filter_calendar()` / `prune_calendar()`, the datetime engine
(`base_calendar`, `expand_calendar`, `datetime_to_timeslice`,
`as_timeframe`), `calendar_map()` / `calendar_map_between()`,
`recast_calendar()` (a rule per column and the share rules included),
`recast_to_datetime()` / `recast_from_datetime()`, `join_calendar()`, the
timeslice conversions (`tsl2*`, `dtm2tsl`, `hour2HOUR`, `yday2YDAY`),
`calendar_layout()`, `calendar_id()`, `calendar_tree()` and
`upgrade_calendar()`. The figures (`gg_calendar`, `geom_calendar`, the wall
layouts) stay in R.

Function names and argument order match R; the `clear_*` functions also take
`name`. R's `summary(x)` is `calendar_summary(x)` and `print(x)` is
`str(x)`. Error and warning messages are R's. The name of a subset of many
members ends in a hash that differs between the bindings, and so does the
name part of its `calendar_id()`.

Datetimes are pyarrow timestamps (or numpy, pandas, polars, Python
datetimes); fields are read in the array's time zone with lubridate's
conventions. Data may be pyarrow, pandas, polars or a lazy pyarrow
Dataset / polars LazyFrame, and results come back in the caller's type.

## Provenance

The R package is the original implementation. This Python binding was
translated from it with the AI coding assistant Claude Code, function by
function, and is checked against results generated from the R sources
(see Verification below). Human review and contributions are very
welcome; issues and pull requests go to
<https://github.com/optimal2050/timescales>.

## Verification

* `specs/golden/` -- the language-neutral cases the R suite also replays,
  with the calendar structure files of `specs/calendars/`;
* `specs/json/` -- a broad set written by `tools/specs/make_json_goldens.R`
  from the R sources: every catalog calendar with its identity, datetime
  labelling across leap years, fiscal anchors, UTC offsets and time zones,
  crosswalks, every recast rule, hour blocks, timeslices left out,
  navigation, joins and conversions, with warning and error text;
* `tests/test_definition_roundtrip.py` -- definition files written by R and
  read here, and written here and read by R (`tests/r/roundtrip.R`; the
  environment variable `TIMESCALES_RSCRIPT` names the Rscript to run).

```sh
python -m venv .venv
.venv/Scripts/python -m pip install -e "../../nestedscales/python" -e ".[test]" pyyaml
.venv/Scripts/python -m pytest -q
Rscript tools/specs/make_json_goldens.R      # from the repository root
```
