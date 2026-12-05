"""The package as a whole: what it takes from the engine, what it exports
and documents, and the files it ships."""
import ast
import inspect
import subprocess
import sys
import typing
from pathlib import Path

import nestedscales as ns
import pyarrow as pa
import pytest
from nestedscales import extend

import timescales as ts

SRC = Path(ts.__file__).resolve().parent
ENGINE = "nestedscales"
# the one submodule of the engine made for packages built on it
PUBLIC_SUBMODULES = {"extend"}


def engine_uses(tree):
    """(what, name) of every use of the engine in a module: imported
    modules, imported names, and attributes read off an imported engine
    module."""
    uses, aliases = [], set()
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            for a in node.names:
                if a.name == ENGINE or a.name.startswith(ENGINE + "."):
                    uses.append(("module", a.name))
                    aliases.add((a.asname or a.name).split(".")[0])
        elif isinstance(node, ast.ImportFrom) and node.level == 0 and node.module \
                and (node.module == ENGINE or node.module.startswith(ENGINE + ".")):
            uses.append(("module", node.module))
            for a in node.names:
                uses.append(("name", a.name))
                if node.module == ENGINE and a.name in PUBLIC_SUBMODULES:
                    aliases.add(a.asname or a.name)
    for node in ast.walk(tree):
        if isinstance(node, ast.Attribute) and isinstance(node.value, ast.Name) \
                and node.value.id in aliases:
            uses.append(("attribute", node.attr))
    return uses


def test_only_public_names_of_the_engine_are_used():
    files = sorted(SRC.rglob("*.py"))
    assert len(files) >= 18
    seen = set()
    for f in files:
        tree = ast.parse(f.read_text(encoding="utf-8"), filename=str(f))
        for what, name in engine_uses(tree):
            seen.add(name)
            if what == "module":
                sub = name.split(".")[1:]
                assert not sub or (len(sub) == 1 and sub[0] in PUBLIC_SUBMODULES), \
                    "%s imports %s" % (f.name, name)
            else:
                assert not name.startswith("_"), "%s uses %s.%s" % (
                    f.name, ENGINE, name)
        # the private methods and the class attribute a subclass used to
        # reach for
        text = f.read_text(encoding="utf-8")
        for private in ("._construct(", "._errors(", "._normalise(", "_r_package",
                        "object.__setattr__"):
            assert private not in text, "%s uses %s" % (f.name, private)
    assert {"nestedscales.extend", "scale_init", "scale_construct",
            "register_scale_validator", "set_scale_package", "join_na",
            "recast_complete", "backend_scan", "backend_distinct"} <= seen


def test_the_scan_sees_a_private_use():
    bad = ast.parse("import nestedscales as ns\n"
                    "from nestedscales.recast import _join_na\n"
                    "from nestedscales import extend, _utils\n"
                    "ns._stop('x')\nextend._check_scale(1)\n")
    assert engine_uses(bad) == [
        ("module", "nestedscales"), ("module", "nestedscales.recast"),
        ("name", "_join_na"), ("module", "nestedscales"), ("name", "extend"),
        ("name", "_utils"), ("attribute", "_stop"), ("attribute", "_check_scale")]


def test_import_in_a_fresh_process_holds_no_private_engine_object():
    code = (
        "import sys, types\n"
        "import timescales\n"
        "bad = []\n"
        "for name, mod in sorted(sys.modules.items()):\n"
        "    if name != 'timescales' and not name.startswith('timescales.'):\n"
        "        continue\n"
        "    for k, v in vars(mod).items():\n"
        "        owner = getattr(v, '__module__', None) or ''\n"
        "        own = getattr(v, '__name__', '') or ''\n"
        "        if isinstance(v, types.ModuleType):\n"
        "            owner, own = v.__name__, v.__name__.rsplit('.', 1)[-1]\n"
        "            if owner in ('nestedscales', 'nestedscales.extend'):\n"
        "                continue\n"
        "            if not owner.startswith('nestedscales'):\n"
        "                continue\n"
        "            bad.append((name, k, owner))\n"
        "        elif owner.split('.')[0] == 'nestedscales' and own.startswith('_'):\n"
        "            bad.append((name, k, owner + '.' + own))\n"
        "print(timescales.__version__)\n"
        "print(bad)\n")
    run = subprocess.run([sys.executable, "-c", code], capture_output=True,
                         text=True, timeout=120)
    assert run.returncode == 0, run.stderr
    assert run.stdout.split("\n")[:2] == [ts.__version__, "[]"], run.stdout


def test_the_calendar_class_is_set_up_through_the_engine_interface():
    cal = ts.calendar("m12")
    assert extend.scale_errors(cal) == []
    assert "_r_package" not in vars(ts.Calendar)
    lt = cal.leaftable.set_column(cal.leaftable.column_names.index("share"),
                                  "share", pa.array([-1.0] * 12))
    with pytest.raises(ns.NestedScalesError) as e:
        ts.Calendar(leaftable=lt, timeframes=cal.timeframes, members=cal.members,
                    meta=cal.meta)
    # the package of the R class, and the checks of the subclass
    assert str(e.value).startswith("<timescales::Calendar> object is invalid:")
    assert "`leaftable$share` must be finite numeric values > 0" in str(e.value)
    # nothing here writes into the read-only fields of the engine
    with pytest.raises(TypeError):
        cal.meta["name"] = "x"
    with pytest.raises(TypeError):
        cal.members["MONTH"] = ("m01",)


def test_every_export_is_documented():
    missing = [name for name in ts.__all__
               if callable(getattr(ts, name)) and not inspect.getdoc(getattr(ts, name))]
    assert missing == []
    assert sorted(ts.__all__) == sorted(set(ts.__all__))
    for name in ("calendar_rank", "get_calendar_conversion", "get_calendar_map",
                 "get_calendar_map_between", "get_calendar_rule",
                 "list_calendar_conversions", "list_calendar_maps",
                 "list_calendar_rules", "list_calendar_tokens"):
        assert getattr(ts, name).__doc__ and getattr(ts, name).__module__.startswith(
            "timescales"), name


def test_datetime_functions_state_how_a_naive_datetime_is_read():
    for name in ("datetime_to_timeslice", "dtm2tsl", "as_timeframe", "join_calendar",
                 "recast_from_datetime"):
        doc = inspect.getdoc(getattr(ts, name))
        assert "without a time zone is read as UTC" in " ".join(doc.split()), name
    assert "without a time zone is read as UTC" in " ".join(ts.__doc__.split())


def test_return_annotations():
    for name in ("calendar_rank", "calendar_coverage"):
        hints = typing.get_type_hints(getattr(ts, name))
        assert "return" in hints, name
    unannotated = [name for name in ts.__all__
                   if inspect.isfunction(getattr(ts, name))
                   and getattr(ts, name).__module__.startswith("timescales")
                   and inspect.signature(getattr(ts, name)).return_annotation
                   is inspect.Signature.empty]
    assert unannotated == []


def test_typing_marker_and_packaging():
    assert (SRC / "py.typed").is_file()
    project = SRC.parents[1] / "pyproject.toml"
    if not project.is_file():
        return
    text = project.read_text(encoding="utf-8")
    try:
        import tomllib
    except ImportError:  # Python 3.10
        return
    cfg = tomllib.loads(text)
    assert "Typing :: Typed" in cfg["project"]["classifiers"]
    assert cfg["project"]["license-files"] == ["LICENSE", "NOTICE"]
    # the wheel takes the package directory whole, the marker with it
    assert cfg["tool"]["hatch"]["build"]["targets"]["wheel"]["packages"] == [
        "src/timescales"]
    assert any(d.startswith("pyyaml") for d in
               cfg["project"]["optional-dependencies"]["test"])
