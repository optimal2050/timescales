# Specs and golden tests (cross-language)

Language-agnostic input/output pairs and named calendars. All three language
implementations (R, C++, Python) load fixtures from this directory and must
reproduce identical results.

## Layout

```
specs/
├── calendars/            # named calendars in YAML (ENTSO-E, fiscal year, ...)
└── golden/               # input → expected-output pairs
    ├── 001-basic-nesting/
    │   ├── input.yaml
    │   └── expected.csv
    └── ...
```

## Calendar files

A file under `calendars/` describes one calendar: `name`, `timeframes` (coarsest first), `year_fraction` (the part of the year the calendar was built for), `units` (optional: the length of one unit of a timeframe in hours, by timeframe name) and `leaftable`, one record per leaf timeslice.

A record holds one bare token label per timeframe (`MONTH: m01`, `HOUR: h00`), the id of the leaf in `timeslice` (`m01_h00`, the labels joined by `_`), and three numbers that state its length. `share` is one unit of the timeslice's timeframe as a fraction of the year: one hour for a timeslice of `HOUR`, the timeslice's own length for a month or a quarter. `width` is the length of the timeslice in those units. `weight` is the number of times it repeats; 0 leaves the timeslice out. The part of the year a timeslice stands for is `share x width x weight`; it is not stored in a calendar file and appears in results as `total`. An hour of an average day of January is `share` 1/8760, `width` 1, `weight` 31; the `DAY` block of `s4_hp3` (h06 to h16) is `share` 1/8760, `width` 11, `weight` the days of its season.

Results that list a leaftable (`filter`, `prune`) carry the timeframe columns as bare labels, `timeslice`, `share`, `width`, `weight` and `total`; a join with `meta` attaches the same four numbers as `<name>.share`, `<name>.width`, `<name>.weight` and `<name>.total`.

`json/` holds the broad case files written by `Rscript tools/specs/make_json_goldens.R` from the same R implementation: each case is a call and its result, with every warning and error message.

A datetime argument is written as UTC instants with the time zone it is expressed in (`tz`); a `tz` argument of the call is the zone of the grid. A table result is a list of rows, and one without rows also lists its `columns`, in order. A case may hold `warm`, a list of calls (`fn`, `args`) to make first in the same session with no cache cleared in between: the result of the case must be the same with and without them, which is how the cases on the cache of `calendar_map_between()` are stated. A table marked `ordered` is compared row by row, in order.

Generated and re-verified by the R implementation:
`Rscript tools/specs/make_goldens.R` writes the files (byte-stable), and
`tests/testthat/test-specs-golden.R` re-runs every case against them.
When you change observable behaviour, regenerate the goldens in the same
PR — the diff is the review artifact.
