"""Minimal reader for Xcode .pbxproj files (OpenStep plist format).

Used by tools/preflight.py to get, for one target and configuration:
the source files of its Sources phase and its resolved build settings.
"""
import os
import re


class _Parser:
    _ws = re.compile(r"(\s+|//[^\n]*|/\*.*?\*/)+", re.S)
    _bare = re.compile(r"[A-Za-z0-9_$/:.\-+<>]+")

    def __init__(self, text):
        self.s = text
        self.i = 0

    def skip(self):
        m = self._ws.match(self.s, self.i)
        if m:
            self.i = m.end()

    def value(self):
        self.skip()
        c = self.s[self.i]
        if c == "{":
            self.i += 1
            d = {}
            while True:
                self.skip()
                if self.s[self.i] == "}":
                    self.i += 1
                    return d
                k = self.value()
                self.skip()
                assert self.s[self.i] == "=", self.s[self.i:self.i + 40]
                self.i += 1
                d[k] = self.value()
                self.skip()
                assert self.s[self.i] == ";", self.s[self.i:self.i + 40]
                self.i += 1
        if c == "(":
            self.i += 1
            a = []
            while True:
                self.skip()
                if self.s[self.i] == ")":
                    self.i += 1
                    return a
                a.append(self.value())
                self.skip()
                if self.s[self.i] == ",":
                    self.i += 1
        if c == '"':
            j = self.i + 1
            out = []
            while self.s[j] != '"':
                if self.s[j] == "\\":
                    nxt = self.s[j + 1]
                    out.append({"n": "\n", "t": "\t", '"': '"', "\\": "\\"}.get(nxt, nxt))
                    j += 2
                else:
                    out.append(self.s[j])
                    j += 1
            self.i = j + 1
            return "".join(out)
        m = self._bare.match(self.s, self.i)
        assert m, self.s[self.i:self.i + 40]
        self.i = m.end()
        return m.group(0)


class XcodeProject:
    def __init__(self, xcodeproj_dir):
        self.dir = os.path.abspath(xcodeproj_dir)
        self.project_dir = os.path.dirname(self.dir)
        text = open(os.path.join(self.dir, "project.pbxproj"), encoding="utf-8").read()
        text = text.split("\n", 1)[1] if text.startswith("// !$*UTF8*$!") else text
        self.root = _Parser(text).value()
        self.objects = self.root["objects"]
        self.project = self.objects[self.root["rootObject"]]
        self._parents = {}
        for oid, o in self.objects.items():
            for child in o.get("children", []):
                self._parents[child] = oid

    def targets(self):
        return {self.objects[t]["name"]: t for t in self.project["targets"]}

    def path_of(self, ref_id):
        """Absolute path of a file reference, resolving group-relative paths."""
        parts = []
        cur = ref_id
        while cur is not None:
            o = self.objects[cur]
            tree = o.get("sourceTree", "<group>")
            if "path" in o:
                parts.append(o["path"])
            if tree == "<group>":
                cur = self._parents.get(cur)
                continue
            if tree in ("SOURCE_ROOT", "<absolute>"):
                base = "" if tree == "<absolute>" else self.project_dir
                return os.path.normpath(os.path.join(base, *reversed(parts)))
            return None  # SDKROOT, BUILT_PRODUCTS_DIR, ...
        return os.path.normpath(os.path.join(self.project_dir, self.project.get("projectDirPath", ""), *reversed(parts)))

    def phase_files(self, target_name, isa):
        t = self.objects[self.targets()[target_name]]
        out = []
        for ph in t["buildPhases"]:
            phase = self.objects[ph]
            if phase["isa"] != isa:
                continue
            for bf in phase.get("files", []):
                b = self.objects[bf]
                if "fileRef" in b:
                    out.append((self.objects[b["fileRef"]], self.path_of(b["fileRef"]), b.get("settings", {})))
                elif "productRef" in b:
                    out.append((self.objects[b["productRef"]], None, {}))
        return out

    def settings(self, target_name, configuration="Release"):
        def cfg(list_id):
            for c in self.objects[list_id]["buildConfigurations"]:
                if self.objects[c]["name"] == configuration:
                    return self.objects[c]["buildSettings"]
            return {}
        merged = dict(cfg(self.project["buildConfigurationList"]))
        t = self.objects[self.targets()[target_name]]
        for k, v in cfg(t["buildConfigurationList"]).items():
            if isinstance(v, list) and "$(inherited)" in v and isinstance(merged.get(k), list):
                v = [x for y in v for x in (merged[k] if y == "$(inherited)" else [y])]
            merged[k] = v
        return merged
