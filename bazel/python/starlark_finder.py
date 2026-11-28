"""Import repository-local .bzl sources as Python for differential tests."""

import builtins
import importlib
import importlib.abc
import importlib.util
import os
import sys
from types import SimpleNamespace


class StarlarkFail(Exception):
    """Raised by Starlark's fail() builtin."""


def _fail(message):
    raise StarlarkFail(message)


def _load_for(namespace):
    def load(label, *symbols, **aliases):
        if label.startswith("//"):
            package, _, filename = label[2:].partition(":")
        elif label.startswith(":"):
            package = namespace["__name__"].rpartition(".")[0].replace(".", "/")
            filename = label[1:]
        else:
            raise ImportError(f"unsupported Starlark load: {label!r}")

        if not filename.endswith(".bzl"):
            raise ImportError(f"not a .bzl load: {label!r}")

        module_name = ".".join(filter(None, (package.replace("/", "."), filename[:-4])))
        module = importlib.import_module(module_name)
        for local, exported in [(name, name) for name in symbols] + list(aliases.items()):
            if exported.startswith("_"):
                raise ImportError(f"private symbol {exported!r} in {label!r}")
            namespace[local] = getattr(module, exported)

    return load


class BzlLoader(importlib.abc.Loader):
    def __init__(self, path):
        self.path = path

    def exec_module(self, module):
        namespace = vars(module)
        namespace["__builtins__"] = vars(builtins) | {
            "fail": _fail,
            "load": _load_for(namespace),
            "struct": SimpleNamespace,
            "type": lambda value: type(value).__name__,
        }
        with open(self.path, encoding="latin-1") as source:
            exec(compile(source.read(), self.path, "exec"), namespace)


class BzlFinder(importlib.abc.MetaPathFinder):
    def find_spec(self, fullname, path, target=None):
        filename = fullname.rpartition(".")[2] + ".bzl"
        for entry in sys.path if path is None else path:
            candidate = os.path.join(entry, filename)
            if os.path.isfile(candidate):
                return importlib.util.spec_from_file_location(
                    fullname, candidate, loader=BzlLoader(candidate)
                )
        return None


def pytest_configure():
    sys.meta_path.append(BzlFinder())
