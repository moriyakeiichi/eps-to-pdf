"""Build an arm64 .app with an embedded Ghostscript process using Xcode tools."""
from pathlib import Path
import os
import plistlib
import shutil
import struct
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
CACHE = HERE.parent / ".build" / "eps-tools"
ENGINE = CACHE / "ghostpdl-10.08.0"
CACHE.mkdir(parents=True, exist_ok=True)
def run(*args):
    subprocess.run([str(arg) for arg in args], cwd=HERE, check=True)

# Reuse the signed, self-contained engine and its notices for app-only upgrades.
base_app = os.environ.get("EPS2PDF_BASE_APP")
if base_app:
    base = Path(base_app).resolve() / "Contents"
    run("codesign", "--verify", "--deep", "--strict", base.parent)
    helper = base / "Helpers/gs"
    if subprocess.check_output([helper, "--version"], text=True).strip() != "10.08.0":
        raise SystemExit("Expected Ghostscript 10.08.0")
    notices = base / "Resources/Licenses/Ghostscript"
else:
    helper = ENGINE / "bin/gs"
    notices = ENGINE
if not helper.exists():
    run("bash", "build-engine.sh", CACHE)
if any(not lib.strip().startswith(("/usr/lib/", "/System/Library/")) for lib in
       subprocess.check_output(["otool", "-L", helper], text=True).splitlines()[1:]):
    raise SystemExit("Ghostscript has external dependencies.")
compiler = ["xcrun", "swiftc", "-O", "-target", "arm64-apple-macosx13.0",
            "-module-cache-path", CACHE.parent / "swift-cache"]
run(*compiler, *sorted((HERE/"src").glob("*.swift")), "-o", CACHE/"EPS2PDF")
run(*compiler, "make_icons.swift", "-o", CACHE/"icon-builder")
run(CACHE/"icon-builder", CACHE)
with tempfile.TemporaryDirectory(prefix="eps-build-") as stage:
    package = Path(stage) / "EPS2PDF"
    app = package / "EPS2PDF.app"
    contents = app / "Contents"
    resources = contents / "Resources"
    helpers = contents / "Helpers"
    executable = contents / "MacOS"
    for folder in (resources, helpers, executable):
        folder.mkdir(parents=True, exist_ok=True)
    shutil.copy(CACHE / "EPS2PDF", executable / "EPS2PDF")
    shutil.copy(helper, helpers / "gs")
    run("codesign", "--force", "--sign", "-", helpers / "gs")
    info = dict(CFBundleName="EPS2PDF", CFBundleDisplayName="EPS2PDF", CFBundleExecutable="EPS2PDF",
                CFBundleIdentifier="local.pdfdroptools.eps2pdf", CFBundleVersion="3",
                CFBundleDevelopmentRegion="ja", CFBundleLocalizations=["ja"],
                CFBundleShortVersionString="1.2", CFBundlePackageType="APPL",
                CFBundleIconFile="AppIcon", NSHighResolutionCapable=True,
                LSMinimumSystemVersion="13.0", NSSupportsAutomaticGraphicsSwitching=True,
                NSHumanReadableCopyright="EPS2PDF • Ghostscript 10.08.0 • AGPL-3.0-or-later",
                UTImportedTypeDeclarations=[dict(UTTypeIdentifier="com.adobe.encapsulated-postscript",
                      UTTypeDescription="Encapsulated PostScript",UTTypeConformsTo=["public.data"],
                      UTTypeTagSpecification={"public.filename-extension":["eps","epsf"],"com.apple.ostype":"EPSF"})],
                CFBundleDocumentTypes=[
                    dict(CFBundleTypeName="EPS", CFBundleTypeRole="Viewer", LSHandlerRank="None",
                         CFBundleTypeExtensions=["eps","EPS","epsf","EPSF"],
                         LSItemContentTypes=["com.adobe.encapsulated-postscript", "com.adobe.illustrator.epsf"]),
                    dict(CFBundleTypeName="Folder",CFBundleTypeRole="Viewer", LSHandlerRank="None",
                         LSItemContentTypes=["public.folder"])])
    (contents/"Info.plist").write_bytes(plistlib.dumps(info))
    chunks = []
    for tag, size in (("icp4","16x16"),("icp5","32x32"),("icp6","32x32@2x"),
                      ("ic07","128x128"),("ic08","256x256"),("ic09","512x512"),
                      ("ic10","512x512@2x"),("ic11","16x16@2x"),("ic12","32x32@2x"),
                      ("ic13","128x128@2x"),("ic14","256x256@2x")):
        payload=(CACHE / "EPS.iconset" / ("icon_"+size+".png")).read_bytes()
        chunks.append(tag.encode("ascii") + struct.pack(">I",len(payload)+8) + payload)
    payload=b"".join(chunks)
    (resources/"AppIcon.icns").write_bytes(b"icns"+struct.pack(">I",len(payload)+8)+payload)
    for doc in ("LICENSE","doc/COPYING","DroidSansFallback.NOTICE","brotli/LICENSE","freetype/LICENSE.TXT",
                "freetype/docs/FTL.TXT","freetype/docs/GPLv2.TXT","jbig2dec/COPYING","jbig2dec/LICENSE",
                "jpeg/README","lcms2mt/COPYING","libpng/LICENSE","openjpeg/LICENSE","zlib/LICENSE","tiff/LICENSE.md",
                "expat/COPYING","extract/COPYING"):
        dest=resources / "Licenses" / "Ghostscript" / doc
        dest.parent.mkdir(exist_ok=True,parents=True)
        shutil.copyfile(notices / doc, dest)
    for dest in (resources,package):
        shutil.copyfile(HERE/"使い方.txt",dest/"使い方.txt")
    run("codesign", "--force", "--sign", "-", app)
    run("codesign", "--verify", "--deep", "--strict", app)
    source = package / "Source"
    source.mkdir()
    for filename in ["build.py","make_icons.swift","build-engine.sh","LICENSE","使い方.txt","test.sh","test-ui.sh"]:
        shutil.copy(HERE/filename,source/filename)
    for folder in ("src","tests","examples"):
        shutil.copytree(HERE/folder,source/folder,ignore=shutil.ignore_patterns(".DS_Store","__pycache__"))
    shutil.copytree(HERE/"examples",package/"Examples",ignore=shutil.ignore_patterns(".DS_Store"))
    target = HERE.parent / "output"
    target.mkdir(exist_ok=True)
    name = "EPS2PDF"
    version = 1
    while (target/name).exists() or (target/(name+"-Mac.zip")).exists():
        version+=1
        name="EPS2PDF-"+str(version)
    archive=target/(name+"-Mac.zip")
    run("ditto","-c","-k","--norsrc","--noextattr","--keepParent",package,archive)
    shutil.copytree(package,target/name,copy_function=shutil.copy)
    # Finder can attach a FinderInfo record to an app inside a synced folder.
    # Verify the archive in a private staging directory without Finder metadata.
    run("codesign","--verify","--deep",target/name/"EPS2PDF.app")
    run("ditto","-x","-k",archive,Path(stage)/"verify")
    run("codesign","--verify","--strict","--deep",Path(stage)/"verify/EPS2PDF/EPS2PDF.app")
    print(target/name/"EPS2PDF.app")
    print(archive)
