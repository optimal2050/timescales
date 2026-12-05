"""Internal utilities (port of R/utils.R).

Errors and warnings are nestedscales' classes, so one `except` catches a
failure anywhere in the stack.
"""
from __future__ import annotations

import math
import os
import sys
import warnings
from collections.abc import Iterable
from typing import Any

from nestedscales import NestedScalesError, NestedScalesWarning

_PACKAGE_DIR = os.path.dirname(os.path.abspath(__file__))


def _stop(msg: str, *args: object) -> None:
    raise NestedScalesError(msg % args if args else msg)


def _user_stacklevel() -> int:
    """The `stacklevel` of `warnings.warn()`, called in the function that
    calls this one, that names the first frame outside the package."""
    level = 1
    frame = sys._getframe(1)
    while frame is not None and os.path.dirname(
            os.path.abspath(frame.f_code.co_filename)) == _PACKAGE_DIR:
        frame = frame.f_back
        level += 1
    return level


def _warn(msg: str, *args: object) -> None:
    warnings.warn(msg % args if args else msg, NestedScalesWarning,
                  stacklevel=_user_stacklevel())


def _one_year(y: object) -> int | None:
    """One year as an int: integers, real numbers (truncated, as R's
    `as.integer()`) and numeric strings; None for anything else."""
    if isinstance(y, bool):
        return None
    if hasattr(y, "as_py"):
        y = y.as_py()
    if hasattr(y, "item") and not isinstance(y, (int, float, str)):
        try:
            y = y.item()
        except (TypeError, ValueError):
            return None
    if isinstance(y, bool):
        return None
    if isinstance(y, int):
        return y
    if isinstance(y, str):
        try:
            y = float(y.strip())
        except ValueError:
            return None
    if isinstance(y, float):
        return int(y) if math.isfinite(y) else None
    return None


def _years(year: Any) -> list[int]:
    """`year` as a list of ints: one year or a sequence of them. Empty when
    there is none or any entry is not a year; the caller raises."""
    if year is None:
        return []
    if isinstance(year, (str, bytes)) or not hasattr(year, "__iter__") or \
            getattr(year, "ndim", 1) == 0:
        vals = [year]
    else:
        vals = year.to_pylist() if hasattr(year, "to_pylist") else list(year)
    out = [_one_year(y) for y in vals]
    return [] if any(y is None for y in out) else out


def _preview(x: Iterable[object], n: int = 3) -> str:
    x = [str(v) for v in x]
    if len(x) <= n:
        return ", ".join(x)
    return "%s, ... (%d total)" % (", ".join(x[:n]), len(x))


def _as_list(x: object) -> list:
    """A string or a sequence as a list (a bare string is one element)."""
    if x is None:
        return []
    if isinstance(x, str):
        return [x]
    if hasattr(x, "to_pylist"):
        return x.to_pylist()
    return list(x)


def _check_calendar(x: object, arg: str = "calendar"):
    """`x` as a Calendar in the current form: an earlier stored form is
    converted, anything else is refused."""
    from .calendar_class import Calendar
    from .members import _upgrade_calendar

    if not isinstance(x, Calendar):
        _stop("`%s` must be a Calendar object", arg)
    return _upgrade_calendar(x)


def _calendar_name(cal, require: bool = True, arg: str = "calendar") -> str:
    nm = cal.meta.get("name") or ""
    if require and not (isinstance(nm, str) and nm != ""):
        _stop("`%s` has no name; conversion and attach need a named calendar -- set "
              "meta$name, or build it with calendar()/calendar_build(), which name "
              "automatically", arg)
    return nm


def _check_timeframe(cal, timeframe: object, arg: str = "timeframe") -> None:
    tfs = list(cal.frames)
    bad = [t for t in _as_list(timeframe) if t not in [*tfs, "ANNUAL"]]
    if bad:
        _stop('`%s` must be "ANNUAL" or one of the calendar\'s timeframes (%s); '
              "got %s", arg, ", ".join(tfs), _preview(bad))
