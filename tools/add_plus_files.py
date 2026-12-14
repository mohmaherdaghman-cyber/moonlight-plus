"""Add every file in Limelight/Plus to Moonlight.xcodeproj (iOS target only).

Idempotent: files already referenced are skipped.
Usage: python add_plus_files.py <repo root>
"""
import hashlib
import os
import re
import sys

root = sys.argv[1]
pbx_path = os.path.join(root, "Moonlight.xcodeproj", "project.pbxproj")
plus_dir = os.path.join(root, "Limelight", "Plus")
IOS_SOURCES = "FB290CEA19B2C406004C83CF"
INPUT_GROUP = "FB89460919F646E200339C8A"

pbx = open(pbx_path, encoding="utf-8").read()


def new_id(seed):
    return hashlib.md5(("mlp:" + seed).encode()).hexdigest()[:24].upper()


files = sorted(f for f in os.listdir(plus_dir) if f.endswith((".h", ".m")))
group_id = new_id("group:Plus")

if group_id not in pbx:
    # Put the Plus group next to Input inside the Limelight group
    m = re.search(r"(\n\t\t(\w{24}) /\* \w+ \*/ = \{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = \((?:(?!\);).)*?" + INPUT_GROUP + r" /\* Input \*/,)", pbx, re.S)
    if not m:
        sys.exit("Limelight group not found")
    pbx = pbx.replace(m.group(1), m.group(1) + f"\n\t\t\t\t{group_id} /* Plus */,", 1)
    group_def = (f"\t\t{group_id} /* Plus */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n\t\t\t);\n"
                 f"\t\t\tpath = Plus;\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
    pbx = pbx.replace("/* End PBXGroup section */", group_def + "/* End PBXGroup section */", 1)

added = []
for f in files:
    ref = new_id("ref:" + f)
    if ref in pbx:
        continue
    ftype = "sourcecode.c.h" if f.endswith(".h") else "sourcecode.c.objc"
    pbx = pbx.replace("/* End PBXFileReference section */",
                      f"\t\t{ref} /* {f} */ = {{isa = PBXFileReference; lastKnownFileType = {ftype}; path = {f}; sourceTree = \"<group>\"; }};\n/* End PBXFileReference section */", 1)
    # add to group children
    pbx = re.sub(r"(\t\t" + group_id + r" /\* Plus \*/ = \{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = \(\n)",
                 lambda mm: mm.group(1) + f"\t\t\t\t{ref} /* {f} */,\n", pbx, count=1)
    if f.endswith(".m"):
        bf = new_id("build:" + f)
        pbx = pbx.replace("/* End PBXBuildFile section */",
                          f"\t\t{bf} /* {f} in Sources */ = {{isa = PBXBuildFile; fileRef = {ref} /* {f} */; }};\n/* End PBXBuildFile section */", 1)
        pbx = re.sub(r"(\t\t" + IOS_SOURCES + r" /\* Sources \*/ = \{\n\t\t\tisa = PBXSourcesBuildPhase;\n\t\t\tbuildActionMask = \d+;\n\t\t\tfiles = \(\n)",
                     lambda mm: mm.group(1) + f"\t\t\t\t{bf} /* {f} in Sources */,\n", pbx, count=1)
    added.append(f)

open(pbx_path, "w", encoding="utf-8", newline="\n").write(pbx)
print("added:", ", ".join(added) or "nothing")
