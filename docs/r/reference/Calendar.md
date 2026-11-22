# Calendar (S7 class)

A nested time partition: a flat table of weighted leaf timeslices plus
the ordered hierarchy of timeframes that produced them.

## Usage

``` r
Calendar(leaftable, timeframes, members, meta = list())
```

## Arguments

- leaftable:

  `data.frame` with columns `share` and `weight` plus one column per
  timeframe in `timeframes`, each holding the member of the row at that
  timeframe. The finest timeframe column must be unique.

- timeframes:

  Ordered character vector of timeframe names (coarsest first); each
  name must appear as a column in `leaftable`.

- members:

  Named list; `members[[tf]]` is the full ordered set of members at
  timeframe `tf`. Must equal `unique(leaftable[[tf]])` as a set.

- meta:

  Named list of model-level attributes (`name`, `desc`, `year_start`,
  `utc_offset_minutes`, `year_fraction`).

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
