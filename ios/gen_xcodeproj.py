#!/usr/bin/env python3
"""Generates FirstLightiOS.xcodeproj (no XcodeGen in this repo).
Shared Mac/iOS sources are referenced in place from ../Sources/FirstLight;
Apple1Core comes in as the local package at the repo root."""
import os, hashlib
os.chdir(os.path.dirname(os.path.abspath(__file__)))
SHARED = ["MachineController","SoundEngine","GlyphFont","StateShim","ResourceBundle",
          "Tapes","Tutorial","Programs","TapeText","TapeDecoder","TapeVerifier",
          "FailureVerifier","Disassembler","ZPExperiment","TerminalView"]
IOS = ["FirstLightiOSApp","IOSRootView","TouchKeyboard","HardwareKeyCapture"]
def uid(s): return hashlib.md5(s.encode()).hexdigest()[:24].upper()
objs=[]
def add(id_, body): objs.append(f"\t\t{id_} = {body};")
files=[]  # (name, path, group)
for n in SHARED: files.append((n+".swift", f"../Sources/FirstLight/{n}.swift", "shared"))
for n in IOS: files.append((n+".swift", f"FirstLightiOS/{n}.swift", "ios"))
bf=[]
for name,path,_ in files:
    add(uid("ref"+path), f'{{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = {name}; path = "{path}"; sourceTree = "<group>"; }}')
    add(uid("bf"+path), f'{{isa = PBXBuildFile; fileRef = {uid("ref"+path)}; }}')
    bf.append(uid("bf"+path))
add(uid("plist"), '{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = "FirstLightiOS/Info.plist"; sourceTree = "<group>"; }')
add(uid("product"), '{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = FirstLightiOS.app; sourceTree = BUILT_PRODUCTS_DIR; }')
add(uid("pkgdep"), f'{{isa = XCSwiftPackageProductDependency; package = {uid("pkgref")}; productName = Apple1Core; }}')
add(uid("pkgref"), '{isa = XCLocalSwiftPackageReference; relativePath = ..; }')
add(uid("pkgbf"), f'{{isa = PBXBuildFile; productRef = {uid("pkgdep")}; }}')
add(uid("srcs"), f'{{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({", ".join(bf)}); runOnlyForDeploymentPostprocessing = 0; }}')
add(uid("fwk"), f'{{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = ({uid("pkgbf")}); runOnlyForDeploymentPostprocessing = 0; }}')
script = r'''set -e
# iOS installd rejects a directory named Resources at the app root ("Missing bundle ID"),
# so ship the files in the resource bundle the shared locator already looks for.
B="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/first-light_FirstLight.bundle"
RES="$B/Resources"
mkdir -p "$RES"
cat > "$B/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>net.mindtricks.firstlight.ios.resources</string><key>CFBundleName</key><string>first-light_FirstLight</string><key>CFBundlePackageType</key><string>BNDL</string></dict></plist>
PL
rsync -a --delete "$SRCROOT/../Sources/FirstLight/Resources/Tapes/" "$RES/Tapes/"
case "$PLATFORM_NAME" in
  iphonesimulator) MIN=-mios-simulator-version-min=17.0 ;;
  *) MIN=-mios-version-min=17.0 ;;
esac
xcrun -sdk "$PLATFORM_NAME" metal $MIN -c "$SRCROOT/../Shaders/CRT.metal" -o "$DERIVED_FILE_DIR/CRT.air"
xcrun -sdk "$PLATFORM_NAME" metallib "$DERIVED_FILE_DIR/CRT.air" -o "$RES/CRT.metallib"
'''
esc = script.replace('\\','\\\\').replace('"','\\"').replace('\n','\\n')
add(uid("shell"), f'{{isa = PBXShellScriptBuildPhase; buildActionMask = 2147483647; files = (); inputPaths = ("$(SRCROOT)/../Shaders/CRT.metal"); name = "Tapes + CRT metallib (iOS)"; outputPaths = ("$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/first-light_FirstLight.bundle/Resources/CRT.metallib"); runOnlyForDeploymentPostprocessing = 0; shellPath = /bin/sh; shellScript = "{esc}"; }}')
add(uid("resph"), '{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }')
sh=[uid("ref"+p) for _,p,g in files if g=="shared"]
ih=[uid("ref"+p) for _,p,g in files if g=="ios"]+[uid("plist")]
add(uid("gshared"), f'{{isa = PBXGroup; children = ({", ".join(sh)}); name = "Shared (Sources/FirstLight)"; sourceTree = "<group>"; }}')
add(uid("gios"), f'{{isa = PBXGroup; children = ({", ".join(ih)}); name = FirstLightiOS; sourceTree = "<group>"; }}')
add(uid("gprod"), f'{{isa = PBXGroup; children = ({uid("product")}); name = Products; sourceTree = "<group>"; }}')
add(uid("gmain"), f'{{isa = PBXGroup; children = ({uid("gios")}, {uid("gshared")}, {uid("gprod")}); sourceTree = "<group>"; }}')
common = 'CODE_SIGN_STYLE = Automatic; GENERATE_INFOPLIST_FILE = NO; INFOPLIST_FILE = FirstLightiOS/Info.plist; IPHONEOS_DEPLOYMENT_TARGET = 17.0; PRODUCT_BUNDLE_IDENTIFIER = net.mindtricks.firstlight.ios; PRODUCT_NAME = FirstLightiOS; SDKROOT = iphoneos; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator"; TARGETED_DEVICE_FAMILY = "1,2"; SWIFT_VERSION = 6.0; ENABLE_USER_SCRIPT_SANDBOXING = NO; SWIFT_STRICT_CONCURRENCY = complete;'
for cfg in ("Debug","Release"):
    add(uid("tcfg"+cfg), f'{{isa = XCBuildConfiguration; buildSettings = {{ {common} }}; name = {cfg}; }}')
    extra = "ONLY_ACTIVE_ARCH = YES; SWIFT_OPTIMIZATION_LEVEL = \"-Onone\";" if cfg=="Debug" else "SWIFT_OPTIMIZATION_LEVEL = \"-O\";"
    add(uid("pcfg"+cfg), f'{{isa = XCBuildConfiguration; buildSettings = {{ {extra} CLANG_ENABLE_MODULES = YES; }}; name = {cfg}; }}')
add(uid("tlist"), f'{{isa = XCConfigurationList; buildConfigurations = ({uid("tcfgDebug")}, {uid("tcfgRelease")}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }}')
add(uid("plist2"), f'{{isa = XCConfigurationList; buildConfigurations = ({uid("pcfgDebug")}, {uid("pcfgRelease")}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }}')
add(uid("target"), f'{{isa = PBXNativeTarget; buildConfigurationList = {uid("tlist")}; buildPhases = ({uid("srcs")}, {uid("shell")}, {uid("fwk")}, {uid("resph")}); buildRules = (); dependencies = (); name = FirstLightiOS; packageProductDependencies = ({uid("pkgdep")}); productName = FirstLightiOS; productReference = {uid("product")}; productType = "com.apple.product-type.application"; }}')
add(uid("proj"), f'{{isa = PBXProject; attributes = {{ BuildIndependentTargetsInParallel = 1; LastUpgradeCheck = 2700; }}; buildConfigurationList = {uid("plist2")}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en, Base); mainGroup = {uid("gmain")}; packageReferences = ({uid("pkgref")}); productRefGroup = {uid("gprod")}; projectDirPath = ""; projectRoot = ""; targets = ({uid("target")}); }}')
out = "// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {\n\t};\n\tobjectVersion = 60;\n\tobjects = {\n" + "\n".join(objs) + f"\n\t}};\n\trootObject = {uid('proj')};\n}}\n"
os.makedirs("FirstLightiOS.xcodeproj", exist_ok=True)
open("FirstLightiOS.xcodeproj/project.pbxproj","w").write(out)
