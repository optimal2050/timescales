# Core timeframe identifiers

Standard timeframe names used for datetime component extraction. These
correspond to hierarchical time divisions from years down to seconds,
plus week-related axes. `HOUR` is the hour of the day (0-23); as a
timeframe of a calendar the share of its timeslices is one hour, in a
calendar of dated hours and in one of average days alike; a timeslice of
it may be a block several hours wide, as the day, night and peak blocks
of the token `hp3` are (see
[`calendar_build()`](https://optimal2050.github.io/timescales/r/reference/calendar_build.md)).

## Usage

``` r
CORE_TIMEFRAMES
```

## Format

Character vector of timeframe names.

## Value

A character vector of the core timeframe names.

## Examples

``` r
CORE_TIMEFRAMES
#>  [1] "YEAR"    "QUARTER" "MONTH"   "MDAY"    "YDAY"    "HOUR"    "MINUTE" 
#>  [8] "SECOND"  "WDAY"    "WHOUR"   "MWEEK"   "WEEK"    "SEASON"  "DAYTYPE"
```
