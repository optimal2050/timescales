"""timescales: calendars and timeslices for modeling.

Python binding of the R package of the same name, built on nestedscales.
Function names and argument order match R.

A *timeframe* is one level of a calendar, a *timeslice* a member of any
timeframe, and a *leaf* (leaf timeslice) a timeslice of the finest timeframe
and one row of the leaftable. "Unit" means a unit of measure only.

A datetime without a time zone is read as UTC by every function that takes
datetimes.
"""
from nestedscales import recast  # the generic of the engine, re-exported as in R

from .base import base_calendar, prune_calendar
from .calendar_class import Calendar, CalendarSummary, calendar_summary
from .catalog import calendar_catalog
from .construct import as_calendar, calendar, calendar_build, calendar_from_leaftable
from .expand import datetime_to_timeslice, expand_calendar
from .join import join_calendar
from .layout import calendar_layout
from .map import (
    calendar_map,
    calendar_map_between,
    clear_calendar_maps,
    get_calendar_map,
    get_calendar_map_between,
    list_calendar_maps,
    register_calendar_map,
    register_calendar_map_between,
)
from .members import calendar_id, calendar_tree, upgrade_calendar
from .navigate import (
    calendar_ancestors,
    calendar_ancestry,
    calendar_children,
    calendar_coverage,
    calendar_descendants,
    calendar_family,
    calendar_leaftable,
    calendar_next,
    calendar_parents,
    calendar_rank,
    calendar_share,
    calendar_source,
    calendar_timeframes,
    calendar_timeslices,
    calendar_width,
    filter_calendar,
)
from .recast import recast_calendar, recast_from_datetime, recast_to_datetime
from .rules import (
    ALIGNMENT_RULES,
    CALENDAR_RULES,
    clear_calendar_conversions,
    clear_calendar_rules,
    get_calendar_conversion,
    get_calendar_rule,
    list_calendar_conversions,
    list_calendar_rules,
    register_calendar_conversion,
    register_calendar_rule,
)
from .timeframes import CORE_TIMEFRAMES, as_timeframe
from .timeslices import (
    dtm2tsl,
    hour2HOUR,
    tsl2dtm,
    tsl2hour,
    tsl2month,
    tsl2yday,
    yday2YDAY,
)
from .tokens import get_calendar_token, list_calendar_tokens, register_calendar_token

__version__ = "0.8.0"

__all__ = [
    "ALIGNMENT_RULES", "CALENDAR_RULES", "CORE_TIMEFRAMES", "Calendar",
    "CalendarSummary", "as_calendar", "as_timeframe", "base_calendar", "calendar",
    "calendar_ancestors", "calendar_ancestry", "calendar_build", "calendar_catalog",
    "calendar_children", "calendar_coverage", "calendar_descendants",
    "calendar_family", "calendar_from_leaftable", "calendar_id", "calendar_layout",
    "calendar_leaftable", "calendar_map", "calendar_map_between", "calendar_next",
    "calendar_parents", "calendar_rank", "calendar_share", "calendar_source",
    "calendar_summary", "calendar_timeframes", "calendar_timeslices",
    "calendar_tree", "calendar_width",
    "clear_calendar_conversions", "clear_calendar_maps", "clear_calendar_rules",
    "datetime_to_timeslice", "dtm2tsl", "expand_calendar", "filter_calendar",
    "get_calendar_conversion", "get_calendar_map", "get_calendar_map_between",
    "get_calendar_rule", "get_calendar_token", "hour2HOUR", "join_calendar",
    "list_calendar_conversions", "list_calendar_maps", "list_calendar_rules",
    "list_calendar_tokens", "prune_calendar", "recast", "recast_calendar",
    "recast_from_datetime", "recast_to_datetime", "register_calendar_conversion",
    "register_calendar_map", "register_calendar_map_between", "register_calendar_rule",
    "register_calendar_token", "tsl2dtm", "tsl2hour", "tsl2month", "tsl2yday",
    "upgrade_calendar", "yday2YDAY",
]
