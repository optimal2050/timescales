# Calendar (S7 class)

A nested time partition: a flat table of weighted leaf timeslices plus
the ordered hierarchy of timeframes that produced them.

## Usage

``` r
Calendar(leaftable, timeframes, members, meta = list())
```

## Arguments

- leaftable:

  `data.frame` with a numeric column `share`, optionally `width` and
  `weight` (1 where absent), plus one column per timeframe in
  `timeframes`, each holding the member of the row at that timeframe.
  The finest timeframe column must be unique. The column `total` is
  computed.

- timeframes:

  Ordered character vector of timeframe names (coarsest first); each
  name must appear as a column in `leaftable`.

- members:

  Named list; `members[[tf]]` is the full ordered set of members at
  timeframe `tf`. Must equal `unique(leaftable[[tf]])` as a set.

- meta:

  Named list of model-level attributes (`name`, `desc`, `year_start`,
  `utc_offset_minutes`, `year_fraction`, `units`; for a subset also
  `sampled_from`, the record of the calendar it was taken from, see
  [`calendar_source()`](https://optimal2050.github.io/timescales/r/reference/calendar_source.md)).

## Value

A `Calendar` object: an S7 object with properties `leaftable`,
`timeframes`, `members` and `meta`.

## Details

Construct with
[`calendar()`](https://optimal2050.github.io/timescales/r/reference/calendar_build.md)
from the catalog,
[`calendar_build()`](https://optimal2050.github.io/timescales/r/reference/calendar_build.md)
from tokens, or
[`calendar_from_leaftable()`](https://optimal2050.github.io/timescales/r/reference/calendar_from_leaftable.md)
from a leaftable.

The members of a timeframe are the nodes of the hierarchy at that
timeframe: `m01` at `MONTH`, `m01_h00` at `HOUR`. Each timeframe column
of the leaftable holds the member of its row, so a later timeframe nests
in the earlier ones and the finest timeframe identifies the rows: it is
the leaf column, and its members are the leaf timeslices. The label a
token gives a member inside its parent (`h00`) is not stored; it is read
off the member name where needed. A timeframe whose codes cross-cut the
others (a grouping added on top) is allowed anywhere but in the finest
position.

## Share, width and weight

Three numbers state the length of a leaf timeslice.

- `share` is one unit of the timeslice's timeframe, as a fraction of the
  year: one hour of the year for a timeslice counted in hours, and the
  timeslice's own length for a month, a season, a day or a week.

- `width` is the length of the timeslice on the time axis, in those
  units, within its cycle. It is 1 unless given; any value above 0 is
  valid.

- `weight` is the number of times the timeslice repeats: the days an
  hour of an average day stands for, or the multiplicity of a sampled
  timeslice. It is 1 unless given. A weight of 0 leaves the timeslice
  out: the calendar keeps the row, and with it the whole structure of
  the year, and the timeslice takes no part in coverage, recasts or
  figures.

The time a timeslice stands for is `share x width x weight`. It is kept
in the derived column `total`, which the constructor computes, and over
the timeslices of positive weight it sums to the part of the year the
calendar covers (`meta$year_fraction`; 1 for a complete or an averaged
design). Aggregation, coverage and the figures work with `total`.

|                                                   |         |       |        |
|---------------------------------------------------|---------|-------|--------|
| timeslice                                         | share   | width | weight |
| a dated hour (`d365_h24`)                         | 1 hour  | 1     | 1      |
| an hour of an average day (`WIN_h12` of `s4_h24`) | 1 hour  | 1     | 90     |
| an hour-type block (`WIN_DAY` of `s4_hp3`)        | 1 hour  | 11    | 90     |
| a weekday (`MON` of `wd7`)                        | 1 day   | 1     | 52.14  |
| a month (`m01` of `m12`)                          | 31 days | 1     | 1      |

## Units

The unit of a timeframe may be declared in `meta$units`, a named numeric
vector of hours by timeframe (`c(HOUR = 1)`; a timeframe of
quarter-hours would declare 0.25). The share of every timeslice of a
finest timeframe with a declared unit must be that unit, and `width`
counts it. A timeframe without one is its own unit: the share is the
timeslice's own length. Both forms of one timeslice are valid and stand
for the same time: a month as `share` = 744 hours, `width` 1 with no
unit, or as `share` = 1 hour, `width` 744 with `units = c(MONTH = 1)`. A
timeframe named `HOUR` has the unit of one hour in every calendar,
declared or not: the share of its timeslices is one hour. An hour of an
average day is one hour that repeats, and a calendar that puts the days
into its share is not valid. A timeslice of `HOUR` may be several hours
wide: the hour types of the token `hp3` (`DAY`, `PEAK`, `NIGHT`) are
blocks of 11, 4 and 9 hours. The tokens `h24` and `hp3` declare the
unit, so the catalog designs built from them carry `HOUR = 1`. The units
are not part of the identity of the calendar
([`calendar_id()`](https://optimal2050.github.io/timescales/r/reference/calendar_id.md)).
