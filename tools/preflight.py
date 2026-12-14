#!/usr/bin/env python3
"""Moonlight+ pre-flight check: catch build failures locally before a Codemagic build.

Runs on Linux/WSL with xtool's Darwin SDK (or on a Mac with Xcode). It mirrors the
Xcode Release archive of the iOS app as closely as it can without Xcode:

  1. project   every file in the targets exists, every source under Limelight/ is in
               a target, Moonlight+ identity and coexistence settings are intact
  2. resources Info.plist, storyboards/xibs (XML + custom classes exist), asset catalog
               JSON + referenced images, Core Data model XML
  3. compile   every .m/.c of the "Moonlight" target and of "moonlight-common"
               (moonlight-common-c, enet, nanors) with the iOS SDK, the same defines,
               header paths, prefix header and the exact warning flags Xcode uses
  4. link      the app binary with the same libraries and frameworks (ld64.lld)

Fails (exit 1) on:
  - any compiler error (this includes warnings the project turns into errors, e.g.
    -Werror=return-type, and those Apple's clang treats as errors by default)
  - any warning on a line Moonlight+ added or changed (Limelight/Plus, and our edits
    in upstream files, compared with the upstream merge-base). Upstream's own warnings
    are listed but do not fail.
  - undefined symbols or other link errors, project/resource problems.

Usage: python3 tools/preflight.py [--jobs N] [--no-link] [--zip-dir DIR] [-v]
On Windows use tools/preflight.sh, which runs this inside WSL.
"""
import argparse
import concurrent.futures as cf
import hashlib
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import time
import urllib.request
import xml.etree.ElementTree as ET
import zipfile

os.environ["GIT_OPTIONAL_LOCKS"] = "0"  # never touch the index of a checkout shared with Windows git

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xcodeproj import XcodeProject  # noqa: E402

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE = os.path.expanduser(os.environ.get("MLP_PREFLIGHT_CACHE", "~/.cache/moonlight-plus-preflight"))

# Pinned dependency downloads (must match what Xcode/Codemagic use).
OPENSSL_VERSION = "4.1.1000"  # Package.resolved pin of krzyzanowskim/OpenSSL-Package
OPENSSL_URL = f"https://github.com/krzyzanowskim/OpenSSL/releases/download/{OPENSSL_VERSION}/OpenSSL.xcframework.zip"
OPENSSL_SHA256 = "ddd170787481af63534baaef56ed26839eccbb022d1eb8580dd9d2847fc5fcec"  # from its Package.swift
DEPS_URL = "https://github.com/moonlight-stream/moonlight-mobile-deps/releases/download/v1/moonlight-apple-deps.zip"
DEPS_SHA256 = "b155c4a5140d8331ef63674229cd813dc4ab64ae775f32f106459a42bdfac87c"

# Xcode 27.2's RECOMMENDED_IPHONEOS_DEPLOYMENT_TARGET (MinimumOSVersion of the real build).
RECOMMENDED_IOS = "17.0"
APP_TARGET = "Moonlight"
EXPECTED_BUNDLE_ID = "com.mohmaherdaghman-cyber.moonlightplus"

RESULTS = {"errors": [], "warnings": []}
WARNINGS_OK = False


def fail(stage, msg):
    RESULTS["errors"].append((stage, msg))


def note(stage, msg):
    RESULTS["warnings"].append((stage, msg))


def rel(p):
    return os.path.relpath(p, REPO) if p and p.startswith(REPO) else p


# ---------------------------------------------------------------- toolchain

def find_toolchain():
    tc = {}
    if sys.platform == "darwin":
        tc["sdk"] = subprocess.check_output(["xcrun", "--sdk", "iphoneos", "--show-sdk-path"], text=True).strip()
        tc["clang"] = subprocess.check_output(["xcrun", "-f", "clang"], text=True).strip()
        tc["ld"] = None
        tc["ar"] = subprocess.check_output(["xcrun", "-f", "libtool"], text=True).strip()
        tc["rt"] = None
        return tc
    bundle = os.path.expanduser("~/.swiftpm/swift-sdks/darwin.artifactbundle")
    sdk = os.environ.get("MLP_IOS_SDK") or os.path.join(bundle, "Developer/Platforms/iPhoneOS.platform/Developer/SDKs/iPhoneOS.sdk")
    if not os.path.isdir(sdk):
        sys.exit(f"iOS SDK not found at {sdk}. Install xtool and its Darwin SDK (xtool sdk install), or set MLP_IOS_SDK.")
    clang = shutil.which("clang", path=os.path.expanduser("~/.local/share/swiftly/bin") + os.pathsep + os.environ.get("PATH", ""))
    if not clang:
        sys.exit("clang not found (install Swift with swiftly, as xtool setup does).")
    bindir = os.path.dirname(clang)
    rt = None
    for root, _, files in os.walk(os.path.join(bundle, "Developer/Toolchains")):
        if "libclang_rt.ios.a" in files:
            rt = os.path.join(root, "libclang_rt.ios.a")
    tc.update(sdk=os.path.realpath(sdk), clang=clang,
              ld=os.path.join(bundle, "toolset/bin/ld64.lld"),
              ar=shutil.which("llvm-ar", path=bindir) or shutil.which("llvm-ar"),
              rt=rt)
    return tc


# ---------------------------------------------------------------- dependencies

def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def safe_extract(zip_path, dest):
    real = os.path.realpath(dest)
    with zipfile.ZipFile(zip_path) as z:
        for info in z.infolist():
            target = os.path.realpath(os.path.join(dest, info.filename))
            if os.path.commonpath([real, target]) != real:
                raise RuntimeError(f"unsafe path in {zip_path}: {info.filename}")
            mode = info.external_attr >> 16
            if (mode & 0o170000) == 0o120000:  # symlink
                link = z.read(info).decode()
                dest_of_link = os.path.realpath(os.path.join(os.path.dirname(target), link))
                if os.path.isabs(link) or os.path.commonpath([real, dest_of_link]) != real:
                    raise RuntimeError(f"unsafe symlink in {zip_path}: {info.filename} -> {link}")
                os.makedirs(os.path.dirname(target), exist_ok=True)
                if os.path.lexists(target):
                    os.unlink(target)
                os.symlink(link, target)
            elif info.is_dir():
                os.makedirs(target, exist_ok=True)
            else:
                os.makedirs(os.path.dirname(target), exist_ok=True)
                with z.open(info) as src, open(target, "wb") as dst:
                    shutil.copyfileobj(src, dst)


DOWNLOADS = {"deps": (DEPS_URL, DEPS_SHA256), "openssl": (OPENSSL_URL, OPENSSL_SHA256)}


def fetch(name, zip_dir=None):
    """Return a directory with the extracted, checksum-verified download."""
    url, digest = DOWNLOADS[name]
    out = os.path.join(CACHE, name)
    stamp = os.path.join(out, ".sha256")
    if os.path.exists(stamp) and open(stamp).read().strip() == digest:
        return out
    zdir = zip_dir or os.path.join(CACHE, "dl")
    os.makedirs(zdir, exist_ok=True)
    zp = os.path.join(zdir, name + ".zip")
    if not os.path.exists(zp) or sha256(zp) != digest:
        print(f"  downloading {url}", flush=True)
        urllib.request.urlretrieve(url, zp + ".part")
        os.replace(zp + ".part", zp)
    got = sha256(zp)
    if got != digest:
        sys.exit(f"checksum mismatch for {url}: {got} (expected {digest}). If the project updated this "
                 f"dependency on purpose, update the pin in tools/preflight.py.")
    shutil.rmtree(out, ignore_errors=True)
    safe_extract(zp, out)
    with open(stamp, "w") as f:
        f.write(digest)
    return out


def check_pins():
    """The pins above must match what the project itself asks for."""
    sd = open(os.path.join(REPO, "setup-deps.py"), encoding="utf-8").read()
    vals = dict(re.findall(r'^(ORGANIZATION|PREBUILT_REPO|TAG|ASSET_NAME)\s*=\s*"([^"]+)"', sd, re.M))
    url = "https://github.com/{ORGANIZATION}/{PREBUILT_REPO}/releases/download/{TAG}/{ASSET_NAME}".format(**vals)
    if url != DEPS_URL:
        fail("project", f"setup-deps.py now downloads {url}; update DEPS_URL/DEPS_SHA256 in tools/preflight.py")
    resolved = os.path.join(REPO, "Moonlight.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved")
    pins = json.load(open(resolved, encoding="utf-8")).get("pins", [])
    v = next((p["state"].get("version") for p in pins if p.get("identity") == "openssl-package"), None)
    if v != OPENSSL_VERSION:
        fail("project", f"OpenSSL-Package is pinned to {v}; update OPENSSL_VERSION/OPENSSL_SHA256 in tools/preflight.py")


def frameworks_dir(deps, openssl):
    """-F directory with the iOS slices. 'openssl' is an alias of 'OpenSSL': sources use
    both spellings and macOS's case-insensitive file system resolves them the same way."""
    fw = os.path.join(CACHE, "frameworks")
    os.makedirs(fw, exist_ok=True)
    links = {
        "SDL3.framework": os.path.join(deps, "SDL3.xcframework/ios-arm64/SDL3.framework"),
        "OpenSSL.framework": os.path.join(openssl, "OpenSSL.xcframework/ios-arm64/OpenSSL.framework"),
        "openssl.framework": os.path.join(openssl, "OpenSSL.xcframework/ios-arm64/OpenSSL.framework"),
    }
    for name, target in links.items():
        p = os.path.join(fw, name)
        if os.path.lexists(p):
            os.unlink(p)
        os.symlink(target, p)
    return fw


# ---------------------------------------------------------------- 1. project checks

def check_project(app, common):
    for proj, target in ((app, APP_TARGET), (common, "moonlight-common")):
        for isa in ("PBXSourcesBuildPhase", "PBXResourcesBuildPhase"):
            for obj, path, _ in proj.phase_files(target, isa):
                if path and not os.path.exists(path):
                    fail("project", f"{target}: {isa[3:-10]} file is missing on disk: {rel(path)}")

    in_targets = set()
    for t in app.targets():
        in_targets |= {os.path.normcase(p) for _, p, _ in app.phase_files(t, "PBXSourcesBuildPhase") if p}
    app_sources = {os.path.normcase(p) for _, p, _ in app.phase_files(APP_TARGET, "PBXSourcesBuildPhase") if p}
    for root, _, files in os.walk(os.path.join(REPO, "Limelight")):
        for f in files:
            if not f.endswith((".m", ".mm", ".c", ".swift")):
                continue
            p = os.path.normcase(os.path.join(root, f))
            if os.sep + "Plus" + os.sep in p and p not in app_sources:
                fail("project", f"{rel(p)} is not in the {APP_TARGET} target (run tools/add_plus_files.py)")
            elif p not in in_targets:
                note("project", f"{rel(p)} is not compiled by any target")

    s = app.settings(APP_TARGET)
    if s.get("PRODUCT_BUNDLE_IDENTIFIER") != EXPECTED_BUNDLE_ID:
        fail("project", f"bundle ID is {s.get('PRODUCT_BUNDLE_IDENTIFIER')!r}, expected {EXPECTED_BUNDLE_ID} "
                        "(Moonlight+ must never share the original app's identity)")
    for key in ("CODE_SIGN_ENTITLEMENTS",):
        if s.get(key):
            fail("project", f"{key} is set ({s[key]}): Moonlight+ must not need entitlements (free Apple ID)")
    for t in app.targets():
        if t != APP_TARGET and t != "Moonlight TV":
            fail("project", f"unexpected target {t!r}: one app target only, no extensions (free Apple ID)")


# ---------------------------------------------------------------- 2. resources

KNOWN_UIKIT_PREFIXES = ("UI", "NS", "MK", "WK", "AV", "SK", "GLK", "MTK", "PK", "SCN")


def check_resources(app, implemented):
    s = app.settings(APP_TARGET)
    info = os.path.join(REPO, s["INFOPLIST_FILE"])
    try:
        pl = plistlib.load(open(info, "rb"))
        if pl.get("CFBundleDisplayName") != "Moonlight+":
            fail("resources", f"CFBundleDisplayName is {pl.get('CFBundleDisplayName')!r}, expected 'Moonlight+'")
        schemes = [x for t in pl.get("CFBundleURLTypes", []) for x in t.get("CFBundleURLSchemes", [])]
        if "moonlightplus" not in schemes:
            fail("resources", "URL scheme moonlightplus:// is missing from Info.plist")
        if "moonlight" in schemes:
            fail("resources", "Info.plist claims the original app's moonlight:// scheme")
        for key in ("UIMainStoryboardFile", "UIMainStoryboardFile~ipad", "UILaunchStoryboardName"):
            if key in pl:
                name = pl[key]
                if not any(os.path.splitext(os.path.basename(p))[0] == name
                           for _, p, _ in app.phase_files(APP_TARGET, "PBXResourcesBuildPhase") if p):
                    fail("resources", f"Info.plist {key} = {name!r} but no such storyboard/xib is in the target")
    except Exception as e:  # noqa: BLE001
        fail("resources", f"{rel(info)} is not a valid plist: {e}")

    for _, path, _ in app.phase_files(APP_TARGET, "PBXResourcesBuildPhase"):
        if not path or not os.path.exists(path):
            continue
        if path.endswith((".storyboard", ".xib")):
            try:
                tree = ET.parse(path)
            except ET.ParseError as e:
                fail("resources", f"{rel(path)}: invalid XML: {e}")
                continue
            for el in tree.iter():
                cls = el.get("customClass")
                if cls and not el.get("customModule") and cls not in implemented and not cls.startswith(KNOWN_UIKIT_PREFIXES):
                    fail("resources", f"{rel(path)}: custom class {cls} has no @implementation in the app")
        elif path.endswith(".xcassets"):
            for root, _, files in os.walk(path):
                if "Contents.json" not in files:
                    continue
                cj = os.path.join(root, "Contents.json")
                try:
                    data = json.load(open(cj, encoding="utf-8"))
                except ValueError as e:
                    fail("resources", f"{rel(cj)}: invalid JSON: {e}")
                    continue
                for img in data.get("images", []):
                    fn = img.get("filename")
                    if fn and not os.path.exists(os.path.join(root, fn)):
                        fail("resources", f"{rel(cj)}: references missing file {fn}")
                if root.endswith(".appiconset"):
                    if not any(i.get("filename") and i.get("size") == "1024x1024" for i in data.get("images", [])):
                        fail("resources", f"{rel(cj)}: no 1024x1024 app icon")
        elif path.endswith(".strings"):
            raw = open(path, "rb").read()
            if raw and not raw.startswith(b"bplist"):
                try:
                    raw.decode("utf-16" if raw[:2] in (b"\xff\xfe", b"\xfe\xff") else "utf-8")
                except UnicodeDecodeError:
                    fail("resources", f"{rel(path)}: not UTF-8/UTF-16 text")

    for _, path, _ in app.phase_files(APP_TARGET, "PBXSourcesBuildPhase"):
        if path and path.endswith(".xcdatamodeld"):
            cur = os.path.join(path, ".xccurrentversion")
            try:
                name = plistlib.load(open(cur, "rb"))["_XCCurrentVersionName"]
                if not os.path.isdir(os.path.join(path, name)):
                    fail("resources", f"{rel(cur)}: current version {name} does not exist")
            except Exception as e:  # noqa: BLE001
                fail("resources", f"{rel(cur)}: {e}")
            for v in os.listdir(path):
                c = os.path.join(path, v, "contents")
                if os.path.exists(c):
                    try:
                        ET.parse(c)
                    except ET.ParseError as e:
                        fail("resources", f"{rel(c)}: invalid XML: {e}")


# ---------------------------------------------------------------- Core Data code generation
# Xcode generates Entity+CoreDataClass/.h/.m and Entity+CoreDataProperties.h/.m for entities
# with codeGenerationType="class" (and only the Properties files for "category"), and the app
# imports them (e.g. TemporaryHost.h imports "Host+CoreDataClass.h"). momc is not available
# here, so this writes the same declarations from the model XML.

SCALARS = {"Integer 16": "int16_t", "Integer 32": "int32_t", "Integer 64": "int64_t",
           "Boolean": "BOOL", "Float": "float", "Double": "double"}
OBJECTS = {"String": ("NSString", "copy"), "Date": ("NSDate", "copy"), "Binary": ("NSData", "retain"),
           "Decimal": ("NSDecimalNumber", "copy"), "UUID": ("NSUUID", "copy"), "URI": ("NSURL", "copy"),
           "Integer 16": ("NSNumber", "copy"), "Integer 32": ("NSNumber", "copy"),
           "Integer 64": ("NSNumber", "copy"), "Boolean": ("NSNumber", "copy"), "Float": ("NSNumber", "copy"),
           "Double": ("NSNumber", "copy"), "Transformable": ("NSObject", "retain")}
HEADER = "//\n//  {name}\n//  Generated by tools/preflight.py the way Xcode's Core Data codegen does.\n//\n\n"


def coredata_codegen(model_dir, out_dir):
    cur = plistlib.load(open(os.path.join(model_dir, ".xccurrentversion"), "rb"))["_XCCurrentVersionName"]
    root = ET.parse(os.path.join(model_dir, cur, "contents")).getroot()
    model = os.path.splitext(os.path.basename(model_dir))[0]
    shutil.rmtree(out_dir, ignore_errors=True)
    os.makedirs(out_dir)
    files = {}
    classes = []
    for ent in root.iter("entity"):
        gen = ent.get("codeGenerationType")
        cls = ent.get("representedClassName") or ent.get("name")
        if gen not in ("class", "category"):
            continue
        superclass = "NSManagedObject"
        if ent.get("parentEntity"):
            parent = root.find(f"entity[@name='{ent.get('parentEntity')}']")
            superclass = parent.get("representedClassName") or parent.get("name")
        props, dyn, accessors, fwd = [], [], [], set()
        for el in ent:
            name = el.get("name")
            if el.tag == "attribute":
                t = el.get("attributeType")
                if t in SCALARS and el.get("usesScalarValueType") == "YES":
                    props.append(f"@property (nonatomic) {SCALARS[t]} {name};")
                else:
                    objc_type, mem = OBJECTS.get(t, ("NSObject", "retain"))
                    if t == "Transformable" and el.get("customClassName"):
                        objc_type = el.get("customClassName")
                    props.append(f"@property (nullable, nonatomic, {mem}) {objc_type} *{name};")
                dyn.append(f"@dynamic {name};")
            elif el.tag == "relationship":
                dest_ent = root.find(f"entity[@name='{el.get('destinationEntity')}']")
                dest = (dest_ent.get("representedClassName") or dest_ent.get("name")) if dest_ent is not None else "NSManagedObject"
                if dest != cls:
                    fwd.add(dest)
                if el.get("toMany") == "YES":
                    coll = "NSOrderedSet" if el.get("ordered") == "YES" else "NSSet"
                    props.append(f"@property (nullable, nonatomic, retain) {coll}<{dest} *> *{name};")
                    cap = name[0].upper() + name[1:]
                    accessors += [f"- (void)add{cap}Object:({dest} *)value;",
                                  f"- (void)remove{cap}Object:({dest} *)value;",
                                  f"- (void)add{cap}:({coll}<{dest} *> *)values;",
                                  f"- (void)remove{cap}:({coll}<{dest} *> *)values;"]
                else:
                    props.append(f"@property (nullable, nonatomic, retain) {dest} *{name};")
                dyn.append(f"@dynamic {name};")
        cd_h, pr_h = f"{cls}+CoreDataClass.h", f"{cls}+CoreDataProperties.h"
        if gen == "class":
            classes.append(cls)
            imports = "".join(f'#import "{superclass}+CoreDataClass.h"\n' for _ in [0] if superclass != "NSManagedObject")
            files[cd_h] = (HEADER.format(name=cd_h) + "#import <Foundation/Foundation.h>\n#import <CoreData/CoreData.h>\n" + imports + "\n"
                           + "".join(f"@class {c};\n" for c in sorted(fwd)) + "\nNS_ASSUME_NONNULL_BEGIN\n\n"
                           + f"@interface {cls} : {superclass}\n\n@end\n\nNS_ASSUME_NONNULL_END\n\n#import \"{pr_h}\"\n")
            files[f"{cls}+CoreDataClass.m"] = (HEADER.format(name=f"{cls}+CoreDataClass.m")
                                               + f'#import "{cd_h}"\n\n@implementation {cls}\n\n@end\n')
            base_import = f'#import "{cd_h}"'
        else:
            base_import = f'#import "{cls}.h"'
        acc = (f"\n@interface {cls} (CoreDataGeneratedAccessors)\n\n" + "\n".join(accessors) + "\n\n@end\n") if accessors else ""
        files[pr_h] = (HEADER.format(name=pr_h) + base_import + "\n\nNS_ASSUME_NONNULL_BEGIN\n\n"
                       + f"@interface {cls} (CoreDataProperties)\n\n"
                       + f"+ (NSFetchRequest<{cls} *> *)fetchRequest NS_SWIFT_NAME(fetchRequest());\n\n"
                       + "\n".join(props) + "\n\n@end\n" + acc + "\nNS_ASSUME_NONNULL_END\n")
        files[f"{cls}+CoreDataProperties.m"] = (HEADER.format(name=f"{cls}+CoreDataProperties.m")
                                                + f'#import "{pr_h}"\n\n@implementation {cls} (CoreDataProperties)\n\n'
                                                + f"+ (NSFetchRequest<{cls} *> *)fetchRequest {{\n"
                                                + f"\treturn [NSFetchRequest fetchRequestWithEntityName:@\"{ent.get('name')}\"];\n}}\n\n"
                                                + "\n".join(dyn) + "\n\n@end\n")
    if classes:
        mh = f"{model}+CoreDataModel.h"
        files[mh] = HEADER.format(name=mh) + "#import <CoreData/CoreData.h>\n\n" + "".join(f'#import "{c}+CoreDataClass.h"\n' for c in classes)
        files[f"{model}+CoreDataModel.m"] = HEADER.format(name=f"{model}+CoreDataModel.m") + f'#import "{mh}"\n'
    for name, text in files.items():
        with open(os.path.join(out_dir, name), "w", encoding="utf-8") as f:
            f.write(text)
    return sorted(os.path.join(out_dir, n) for n in files if n.endswith(".m"))


# ---------------------------------------------------------------- 3. compile

def warning_flags(s, objc):
    """Xcode's mapping of the warning build settings, in Xcode's order. Checked flag for flag
    against the clang command lines of all 88 files in a real Codemagic archive (Xcode 27.2)."""
    def on(key, default="NO"):
        return s.get(key, default)

    def flag(key, name, default="NO", aggressive=None):
        v = on(key, default)
        if v == "YES_ERROR":
            return [f"-Werror={name}"]
        if v == "YES_AGGRESSIVE" and aggressive:
            return aggressive
        return [f"-W{name}"] if v in ("YES", "YES_AGGRESSIVE") else [f"-Wno-{name}"]

    f = ["-Wno-trigraphs", "-Wno-missing-field-initializers", "-Wno-missing-prototypes"]
    f += flag("GCC_WARN_ABOUT_RETURN_TYPE", "return-type")
    if on("CLANG_WARN_UNREACHABLE_CODE") == "YES":
        f.append("-Wunreachable-code")
    if on("CLANG_WARN_QUOTED_INCLUDE_IN_FRAMEWORK_HEADER") == "YES":
        f.append("-Wquoted-include-in-framework-header")
    if objc:
        f.append("-Wno-implicit-atomic-properties")
    f += flag("CLANG_WARN_DIRECT_OBJC_ISA_USAGE", "deprecated-objc-isa-usage")  # Xcode passes these to C too
    if objc:
        f.append("-Wno-objc-interface-ivars")
    f += flag("CLANG_WARN_OBJC_ROOT_CLASS", "objc-root-class")
    if objc:
        f.append("-Wno-arc-repeated-use-of-weak")
        if on("CLANG_WARN_OBJC_IMPLICIT_RETAIN_SELF") == "YES":
            f.append("-Wimplicit-retain-self")
        if on("CLANG_WARN__DUPLICATE_METHOD_MATCH") == "YES":
            f.append("-Wduplicate-method-match")
    f += ["-Wno-missing-braces", "-Wparentheses", "-Wswitch"]
    f += flag("GCC_WARN_UNUSED_FUNCTION", "unused-function")
    f += ["-Wno-unused-label", "-Wno-unused-parameter"]
    f += flag("GCC_WARN_UNUSED_VARIABLE", "unused-variable")
    f.append("-Wunused-value")
    f += flag("CLANG_WARN_EMPTY_BODY", "empty-body")
    f += flag("GCC_WARN_UNINITIALIZED_AUTOS", "uninitialized",
              aggressive=["-Wuninitialized", "-Wconditional-uninitialized"])
    f += ["-Wno-unknown-pragmas", "-Wno-shadow", "-Wno-four-char-constants", "-Wno-conversion"]
    f += flag("CLANG_WARN_CONSTANT_CONVERSION", "constant-conversion")
    f += flag("CLANG_WARN_INT_CONVERSION", "int-conversion")
    f += flag("CLANG_WARN_BOOL_CONVERSION", "bool-conversion")
    f += flag("CLANG_WARN_ENUM_CONVERSION", "enum-conversion")
    f.append("-Wno-float-conversion")
    f += flag("CLANG_WARN_NON_LITERAL_NULL_CONVERSION", "non-literal-null-conversion")
    f += flag("CLANG_WARN_OBJC_LITERAL_CONVERSION", "objc-literal-conversion")
    f += flag("GCC_WARN_64_TO_32_BIT_CONVERSION", "shorten-64-to-32")
    f += ["-Wpointer-sign", "-Wno-newline-eof"]
    if objc:
        f += ["-Wno-selector", "-Wno-strict-selector-match"]
        f += flag("GCC_WARN_UNDECLARED_SELECTOR", "undeclared-selector")
        f += flag("CLANG_WARN_DEPRECATED_OBJC_IMPLEMENTATIONS", "deprecated-implementations")
    f.append("-Wno-implicit-fallthrough")
    f.append("-fstrict-aliasing")
    if objc:
        f.append("-Wprotocol")
    f += ["-Wdeprecated-declarations", "-Wno-sign-conversion"]
    f += flag("CLANG_WARN_INFINITE_RECURSION", "infinite-recursion")
    f += flag("CLANG_WARN_COMMA", "comma")
    f += flag("CLANG_WARN_BLOCK_CAPTURE_AUTORELEASING", "block-capture-autoreleasing")
    f += flag("CLANG_WARN_STRICT_PROTOTYPES", "strict-prototypes")
    f.append("-Wno-semicolon-before-method-body")
    # Apple clang treats these as errors by default; make sure this clang does too.
    f += ["-Werror=implicit-function-declaration", "-Werror=int-conversion",
          "-Werror=incompatible-function-pointer-types", "-Werror=implicit-int"]
    return f


def expand(value, proj_dir, sdk, deps_root):
    vals = value if isinstance(value, list) else [value]
    out = []
    for v in vals:
        if v == "$(inherited)":
            continue
        v = v.replace("$(PROJECT_DIR)", proj_dir).replace("$(SRCROOT)", proj_dir).replace("$(SDKROOT)", sdk)
        recursive = v.endswith("/**")
        v = v[:-3] if recursive else v
        if not os.path.isabs(v):
            v = os.path.normpath(os.path.join(proj_dir, v))
        # libs/ is not in the repo: use the verified copy in the cache
        libs = os.path.join(REPO, "libs")
        if v == libs or v.startswith(libs + os.sep):
            v = deps_root + v[len(libs):]
        if not os.path.isdir(v):
            continue
        out.append(v)
        if recursive:
            out += [r for r, _, _ in os.walk(v) if r != v]
    return out


def project_header_dirs(proj):
    """Emulates Xcode's header maps: every header in the project can be found by name."""
    dirs = []
    for oid, o in proj.objects.items():
        if o.get("isa") == "PBXFileReference" and str(o.get("path", "")).endswith(".h"):
            p = proj.path_of(oid)
            if p and os.path.exists(p) and os.path.dirname(p) not in dirs:
                dirs.append(os.path.dirname(p))
    return dirs


def deployment_target(s):
    v = s.get("IPHONEOS_DEPLOYMENT_TARGET", "$(RECOMMENDED_IPHONEOS_DEPLOYMENT_TARGET)")
    return RECOMMENDED_IOS if v.startswith("$(") else v


def compile_units(app, common, tc, deps, fw):
    units = []
    for proj, target in ((app, APP_TARGET), (common, "moonlight-common")):
        s = proj.settings(target)
        base = ["-target", f"arm64-apple-ios{deployment_target(s)}", "-isysroot", tc["sdk"],
                "-fmessage-length=0", "-fdiagnostics-show-note-include-stack", "-fmacro-backtrace-limit=0",
                "-fno-color-diagnostics", "-Os", f"-std={s.get('GCC_C_LANGUAGE_STANDARD', 'gnu11')}"]
        if s.get("CLANG_ENABLE_MODULES") == "YES":
            base += ["-fmodules", f"-fmodules-cache-path={os.path.join(CACHE, 'modules')}"]
        if s.get("GCC_NO_COMMON_BLOCKS") == "YES":
            base.append("-fno-common")
        defines = []
        if s.get("ENABLE_STRICT_OBJC_MSGSEND") == "YES":
            defines.append("OBJC_OLD_DISPATCH_PROTOTYPES=0")
        if s.get("ENABLE_NS_ASSERTIONS") == "NO":
            defines.append("NS_BLOCK_ASSERTIONS=1")
        defs = s.get("GCC_PREPROCESSOR_DEFINITIONS", [])
        defines += [d for d in (defs if isinstance(defs, list) else defs.split()) if d != "$(inherited)"]
        base += [f"-D{d}" for d in defines]
        incs = []
        for d in project_header_dirs(proj):
            incs += ["-iquote", d]
        hsp = expand(s.get("HEADER_SEARCH_PATHS", []), proj.project_dir, tc["sdk"], deps)
        incs += [f"-I{d}" for d in hsp]
        incs += [f"-F{fw}"]
        prefix = []
        if s.get("GCC_PREFIX_HEADER"):
            prefix = ["-include", os.path.join(proj.project_dir, s["GCC_PREFIX_HEADER"])]
        objdir = os.path.join(CACHE, "obj", target)
        os.makedirs(objdir, exist_ok=True)
        sources = [(p, extra) for _, p, extra in proj.phase_files(target, "PBXSourcesBuildPhase") if p]
        for model in [p for p, _ in sources if p.endswith(".xcdatamodeld")]:
            gen = os.path.join(CACHE, "gen", "CoreDataGenerated", os.path.splitext(os.path.basename(model))[0])
            sources += [(m, {}) for m in coredata_codegen(model, gen)]
            incs += ["-I", gen]
        for path, extra in sources:
            if not path.endswith((".m", ".c")):
                continue
            objc = path.endswith(".m")
            cmd = [tc["clang"], "-x", "objective-c" if objc else "c"] + base
            cmd += warning_flags(s, objc)
            if objc and s.get("CLANG_ENABLE_OBJC_ARC") == "YES":
                cmd.append("-fobjc-arc")
            cmd += incs + prefix
            cflags = extra.get("COMPILER_FLAGS")
            if cflags:
                cmd += cflags.split()
            obj = os.path.join(objdir, os.path.splitext(os.path.basename(path))[0] + ".o")
            cmd += ["-c", path, "-o", obj]
            units.append({"target": target, "path": path, "obj": obj, "cmd": cmd})
    return units


DIAG = re.compile(r"^(?P<file>[^:\n]+):(?P<line>\d+):(?P<col>\d+): (?P<kind>warning|error|fatal error): (?P<msg>.*?)(?: \[(?P<flag>-W[^\],]+)[^\]]*\])?$")


def run_unit(u):
    p = subprocess.run(u["cmd"], capture_output=True, text=True, cwd=os.path.dirname(u["path"]))
    diags = []
    for line in p.stderr.splitlines():
        m = DIAG.match(line)
        if m:
            d = m.groupdict()
            d["file"] = os.path.normpath(os.path.join(os.path.dirname(u["path"]), d["file"]))
            diags.append(d)
    return u, p.returncode, diags, p.stderr


def upstream_base():
    for ref in ("upstream/master", "upstream/main"):
        r = git(REPO, "merge-base", "HEAD", ref)
        if r.returncode == 0:
            return r.stdout.strip()
    return "002c6a0"  # upstream commit Moonlight+ started from (docs/DECISIONS.md D1)


_changed_cache = {}
_pinned_cache = {}


def git(cwd, *args):
    return subprocess.run(["git", "-c", "safe.directory=*", *args], cwd=cwd, capture_output=True, text=True)


def repo_root_of(path):
    """Innermost git checkout (the app repo or one of its submodules) holding path."""
    d = os.path.dirname(path)
    while d.startswith(REPO) and d != REPO:
        if os.path.exists(os.path.join(d, ".git")):
            return d
        d = os.path.dirname(d)
    return REPO


def upstream_commit_of(root):
    """The commit of this checkout as upstream had it: the merge-base for the app repo, the
    commit that upstream's tree pins for a (nested) submodule. None if it cannot be found."""
    if root in _pinned_cache:
        return _pinned_cache[root]
    if root == REPO:
        res = upstream_base()
    else:
        parent = repo_root_of(root)
        pc = upstream_commit_of(parent)
        res = None
        if pc:
            out = git(parent, "ls-tree", pc, "--", os.path.relpath(root, parent).replace(os.sep, "/")).stdout.split()
            if len(out) >= 3 and out[1] == "commit" and git(root, "cat-file", "-e", out[2] + "^{commit}").returncode == 0:
                res = out[2]
    _pinned_cache[root] = res
    return res


def our_lines(path):
    """Lines Moonlight+ added or changed in this file, compared with upstream
    (None = the whole file is ours; an empty set = nothing in it is ours)."""
    if path in _changed_cache:
        return _changed_cache[path]
    if not path.startswith(REPO + os.sep):
        res = set()  # SDK and dependency headers
    elif (os.sep + "Plus" + os.sep) in path[len(REPO):]:
        res = None
    else:
        root = repo_root_of(path)
        base = upstream_commit_of(root)
        relp = os.path.relpath(path, root).replace(os.sep, "/")
        if base is None:
            res = set()
            note("compile", f"cannot find upstream's commit for {rel(root)}; its warnings count as upstream")
        elif git(root, "cat-file", "-e", f"{base}:{relp}").returncode != 0:
            res = None  # file added by Moonlight+
        else:
            d = git(root, "diff", "-U0", "--ignore-cr-at-eol", base, "--", relp).stdout
            res = set()
            for m in re.finditer(r"^@@ -\S+ \+(\d+)(?:,(\d+))? @@", d, re.M):
                start, count = int(m.group(1)), int(m.group(2) or 1)
                res.update(range(start, start + count))
    _changed_cache[path] = res
    return res


def is_ours(d):
    lines = our_lines(d["file"])
    return lines is None or int(d["line"]) in lines


def compile_all(units, jobs, verbose):
    t0 = time.time()
    ok = True
    seen = set()
    upstream_warn = {}
    with cf.ThreadPoolExecutor(max_workers=jobs) as ex:
        for u, rc, diags, stderr in ex.map(run_unit, units):
            name = rel(u["path"])
            if rc != 0:
                ok = False
                if not any(d["kind"] != "warning" for d in diags):
                    fail("compile", f"{name}: clang failed:\n{stderr[-2000:]}")
            for d in diags:
                key = (d["file"], d["line"], d["col"], d["msg"])
                if key in seen:
                    continue
                seen.add(key)
                where = f"{rel(d['file'])}:{d['line']}:{d['col']}"
                flag = f" [{d['flag']}]" if d.get("flag") else ""
                if d["kind"] != "warning":
                    fail("compile", f"{where}: {d['kind']}: {d['msg']}{flag}")
                elif is_ours(d):
                    (note if WARNINGS_OK else fail)("compile", f"{where}: warning in Moonlight+ code: {d['msg']}{flag}")
                else:
                    upstream_warn.setdefault(d.get("flag") or "other", []).append(f"{where}: {d['msg']}")
            if verbose:
                print(f"  {'ok ' if rc == 0 else 'ERR'} {name}", flush=True)
    for flag, items in sorted(upstream_warn.items()):
        note("compile", f"{len(items)} upstream warning(s) {flag} (not ours, do not fail the build), e.g. {items[0]}")
    print(f"  compiled {len(units)} files in {time.time() - t0:.0f}s", flush=True)
    return ok


# ---------------------------------------------------------------- 4. link

def link(app, common_units, app_units, tc, deps, fw):
    if not tc.get("ld"):
        note("link", "skipped (no lld in this environment)")
        return
    out = os.path.join(CACHE, "link")
    os.makedirs(out, exist_ok=True)
    lib = os.path.join(out, "libmoonlight-common.a")
    if os.path.exists(lib):
        os.unlink(lib)
    subprocess.run([tc["ar"], "rcs", lib] + [u["obj"] for u in common_units], check=True)
    s = app.settings(APP_TARGET)
    libdirs = expand(s.get("LIBRARY_SEARCH_PATHS[sdk=iphoneos*]", []), app.project_dir, tc["sdk"], deps)
    cmd = [tc["clang"], "-target", f"arm64-apple-ios{deployment_target(s)}", "-isysroot", tc["sdk"], "-Os",
           f"--ld-path={tc['ld']}", "-fuse-ld=lld", "-dead_strip", "-Xlinker", "-rpath", "-Xlinker", "@executable_path/Frameworks",
           "-fobjc-arc", "-fobjc-link-runtime"]
    cmd += [f"-L{d}" for d in libdirs] + [f"-F{fw}"]
    cmd += [u["obj"] for u in app_units]
    # Same libraries/frameworks, same order as the Frameworks phase (Xcode's link line)
    for obj, path, _ in app.phase_files(APP_TARGET, "PBXFrameworksBuildPhase"):
        name = obj.get("name") or obj.get("path") or obj.get("productName") or ""
        base = os.path.basename(name)
        if base.endswith(".framework") or base.endswith(".xcframework"):
            cmd += ["-framework", base.split(".")[0]]
        elif base.endswith(".tbd") or base.endswith(".a"):
            if base == "libmoonlight-common.a":
                cmd.append(lib)
            else:
                cmd.append("-l" + base[3:].rsplit(".", 1)[0])
        elif obj.get("isa") == "XCSwiftPackageProductDependency":
            cmd += ["-framework", obj["productName"]]
    if tc.get("rt"):
        cmd.append(tc["rt"])  # __isPlatformVersionAtLeast (@available) lives in compiler-rt
    cmd += ["-o", os.path.join(out, "Moonlight")]
    t0 = time.time()
    p = subprocess.run(cmd, capture_output=True, text=True)
    errs = [l for l in p.stderr.splitlines() if "error" in l.lower()]
    if p.returncode != 0:
        for l in (errs or p.stderr.splitlines())[:40]:
            fail("link", l.strip())
    print(f"  linked in {time.time() - t0:.0f}s", flush=True)


# ---------------------------------------------------------------- main

def implemented_classes(units):
    names = set()
    for u in units:
        if u["path"].endswith(".m"):
            names.update(re.findall(r"^@implementation\s+(\w+)", open(u["path"], encoding="utf-8", errors="replace").read(), re.M))
    return names


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--jobs", "-j", type=int, default=os.cpu_count() or 4)
    ap.add_argument("--no-link", action="store_true")
    ap.add_argument("--zip-dir", help="directory for the downloaded deps.zip / openssl.zip (tools/preflight.sh "
                                      "downloads them on the Windows side, which is much faster than WSL)")
    ap.add_argument("--print-downloads", action="store_true", help="print 'name.zip url sha256' lines and exit")
    ap.add_argument("--warnings-ok", action="store_true",
                    help="report warnings in Moonlight+ code without failing (errors still fail)")
    ap.add_argument("--verbose", "-v", action="store_true")
    args = ap.parse_args()
    if args.print_downloads:
        for name, (url, digest) in DOWNLOADS.items():
            print(f"{name}.zip {url} {digest}")
        return 0
    global WARNINGS_OK
    WARNINGS_OK = args.warnings_ok

    t0 = time.time()
    print("Moonlight+ pre-flight", flush=True)
    tc = find_toolchain()
    print(f"  SDK {os.path.basename(tc['sdk'])} -> {tc['sdk']}", flush=True)
    app = XcodeProject(os.path.join(REPO, "Moonlight.xcodeproj"))
    common = XcodeProject(os.path.join(REPO, "moonlight-common/moonlight-common.xcodeproj"))

    print("[1/4] project", flush=True)
    check_pins()
    check_project(app, common)
    if not os.path.exists(os.path.join(REPO, "moonlight-common/moonlight-common-c/src/Limelight.h")):
        sys.exit("submodules are missing: run  git submodule update --init --recursive")

    deps = fetch("deps", args.zip_dir)
    openssl = fetch("openssl", args.zip_dir)
    fw = frameworks_dir(deps, openssl)
    units = compile_units(app, common, tc, deps, fw)
    app_units = [u for u in units if u["target"] == APP_TARGET]
    common_units = [u for u in units if u["target"] != APP_TARGET]

    print("[2/4] resources", flush=True)
    check_resources(app, implemented_classes(app_units))

    print(f"[3/4] compile ({len(app_units)} app + {len(common_units)} moonlight-common files, {args.jobs} jobs)", flush=True)
    compiled = compile_all(units, args.jobs, args.verbose)

    print("[4/4] link", flush=True)
    if args.no_link:
        note("link", "skipped (--no-link)")
    elif not compiled:
        note("link", "skipped (compile errors)")
    else:
        link(app, common_units, app_units, tc, deps, fw)

    print("", flush=True)
    for stage, msg in RESULTS["warnings"]:
        print(f"note    [{stage}] {msg}")
    for stage, msg in RESULTS["errors"]:
        print(f"FAIL    [{stage}] {msg}")
    status = "FAILED" if RESULTS["errors"] else "PASSED"
    print(f"\nPre-flight {status}: {len(RESULTS['errors'])} problem(s), {len(RESULTS['warnings'])} note(s), "
          f"{time.time() - t0:.0f}s")
    return 1 if RESULTS["errors"] else 0


if __name__ == "__main__":
    sys.exit(main())
