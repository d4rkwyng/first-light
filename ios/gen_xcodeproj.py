#!/usr/bin/env python3
"""Generates FirstLightiOS.xcodeproj (no XcodeGen in this repo).
Shared Mac/iOS sources are referenced in place from ../Sources/FirstLight;
Apple1Core comes in as the local package at the repo root."""
import os, hashlib
os.chdir(os.path.dirname(os.path.abspath(__file__)))
SHARED = ["MachineController","SoundEngine","GlyphFont","StateShim","ResourceBundle",
          "Tapes","Tutorial","Programs","TapeText","TapeDecoder","TapeVerifier",
          "FailureVerifier","Disassembler","ZPExperiment","TerminalView","KeyboardView",
          # the Mac board, shared as-is (ACI card art is compiled out on iOS)
          "BoardView","BoardLayers","BoardFootprints","BoardPassives","ChipViews","PortViews",
          # the Mac bench scene: wood workbench, Sanyo monitor with knobs, tube + collapse
          "Workbench","MonitorView",
          # the Mac welcome card and guided-tour panel
          "Welcome",
          # the iOS settings sheet's saved switches (UserDefaults keys)
          "BenchSettings",
          # software library (rights-gated on iOS, see SoftwareGate.swift)
          "TapeLoadingToast","SoftwareGate"]
IOS = ["FirstLightiOSApp","IOSRootView","KeyboardPage","BoardPageHost","CreditsView","HardwareKeyCapture",
       "FoldLayout","SoftwareSheet","SettingsSheet"]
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
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>app.firstlight.ios.resources</string><key>CFBundleName</key><string>first-light_FirstLight</string><key>CFBundlePackageType</key><string>BNDL</string></dict></plist>
PL
# Software (an open rights question): the tape images (apple1software.com)
# and Apple's Integer BASIC ROM. Copied only when FL_SHIP_SOFTWARE_FILES is
# YES (Debug, for the --software-library test hook; Release follows the
# FL_SOFTWARE_LIBRARY flag, NO by default); otherwise not copied at all.
# The ROM is the SwiftPM Apple1Software target's file, which this app does
# NOT link (only the Mac app does); here it goes into a bundle of the same
# name, where Apple1Core's locator looks for it. Both bundles are made by
# this phase, before anything is signed. With the flag off nothing is copied
# and nothing is deleted; the last phase asserts that no software file is in
# the app (a leftover from an earlier flag-on build in the same build folder
# fails it: clean the build folder).
SOFT="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/first-light_Apple1Software.bundle"
if [ "$FL_SHIP_SOFTWARE_FILES" = "YES" ]; then
  rsync -a --delete "$SRCROOT/../Sources/FirstLight/Resources/Tapes/" "$RES/Tapes/"
  mkdir -p "$SOFT/ROMs"
  cat > "$SOFT/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>app.firstlight.ios.software</string><key>CFBundleName</key><string>first-light_Apple1Software</string><key>CFBundlePackageType</key><string>BNDL</string></dict></plist>
PL
  cp -p "$SRCROOT/../Sources/Apple1Software/Resources/ROMs/apple1basic.bin" "$SOFT/ROMs/apple1basic.bin"
fi
# Board art: copper, silkscreen and power-net layers only. The ACI card art
# (aci-copper.png) and the photos (Gallery, apple1-smithsonian.jpg) are NOT
# shipped on iOS (rights); remove them if an older build left any behind.
for f in board-copper board-silk board-power; do
  cp -p "$SRCROOT/../Sources/FirstLight/Resources/$f.png" "$RES/$f.png"
done
rm -rf "$RES/aci-copper.png" "$RES/Gallery" "$RES/apple1-smithsonian.jpg"
case "$PLATFORM_NAME" in
  iphonesimulator) MIN=-mios-simulator-version-min=17.0 ;;
  *) MIN=-mios-version-min=17.0 ;;
esac
xcrun -sdk "$PLATFORM_NAME" metal $MIN -c "$SRCROOT/../Shaders/CRT.metal" -o "$DERIVED_FILE_DIR/CRT.air"
xcrun -sdk "$PLATFORM_NAME" metallib "$DERIVED_FILE_DIR/CRT.air" -o "$RES/CRT.metallib"
'''
esc = script.replace('\\','\\\\').replace('"','\\"').replace('\n','\\n')
add(uid("shell"), f'{{isa = PBXShellScriptBuildPhase; buildActionMask = 2147483647; files = (); inputPaths = ("$(SRCROOT)/../Shaders/CRT.metal", "$(SRCROOT)/../Sources/Apple1Software/Resources/ROMs/apple1basic.bin"); name = "Tapes + Integer BASIC ROM (Debug) + board art + CRT metallib (iOS)"; outputPaths = ("$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/first-light_FirstLight.bundle/Resources/CRT.metallib"); runOnlyForDeploymentPostprocessing = 0; shellPath = /bin/sh; shellScript = "{esc}"; }}')
# Rights gate, last phase: a pure ASSERTION, it never deletes. The Integer
# BASIC ROM is in the SwiftPM Apple1Software target, which this app does not
# link, so Apple1Core's package bundle (wozmon, wozaci, charrom2513) never
# carries it; the tapes and the Debug copy of the ROM come only from the
# phase above, and only when FL_SHIP_SOFTWARE_FILES is YES. With it NO (a
# Release build with the flag off) this fails the build if any software file
# is in the app. Deleting files here instead would break the signature Xcode
# already put on the package bundle (round 3: "a sealed resource is
# missing"). The input paths order it after the copy of Apple1Core's bundle
# and after the phase above; it runs every build. The Mac app is unaffected
# (this is the iOS target only).
assertion = r'''set -e
APP="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
CORE="$APP/first-light_Apple1Core.bundle"
[ -s "$CORE/ROMs/wozmon.bin" ] || { echo "error: rights gate: wozmon.bin missing from $CORE/ROMs"; exit 1; }
if [ "$FL_SHIP_SOFTWARE_FILES" = "YES" ]; then
  echo "rights gate: FL_SHIP_SOFTWARE_FILES=YES, Integer BASIC ROM and tapes allowed"
  exit 0
fi
FOUND=$(find "$APP" \( -name apple1basic.bin -o -name Tapes -o -name first-light_Apple1Software.bundle -o -name '*.woz.txt' -o -name '*.bas.txt' \) -print)
if [ -n "$FOUND" ]; then
  echo "$FOUND" | while read -r f; do echo "error: rights gate: software file in the app with FL_SHIP_SOFTWARE_FILES=$FL_SHIP_SOFTWARE_FILES: $f"; done
  exit 1
fi
echo "rights gate: FL_SHIP_SOFTWARE_FILES=$FL_SHIP_SOFTWARE_FILES, no Integer BASIC ROM and no tapes in the app (checked, nothing removed)"
'''
esc2 = assertion.replace('\\','\\\\').replace('"','\\"').replace('\n','\\n')
add(uid("shellstrip"), f'{{isa = PBXShellScriptBuildPhase; alwaysOutOfDate = 1; buildActionMask = 2147483647; files = (); inputPaths = ("$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/first-light_Apple1Core.bundle", "$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/first-light_FirstLight.bundle/Resources/CRT.metallib"); name = "Rights gate: assert no Integer BASIC ROM or tapes (iOS)"; outputPaths = (); runOnlyForDeploymentPostprocessing = 0; shellPath = /bin/sh; shellScript = "{esc2}"; }}')
add(uid("refassets"), '{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = "FirstLightiOS/Assets.xcassets"; sourceTree = "<group>"; }')
add(uid("refpriv"), '{isa = PBXFileReference; lastKnownFileType = text.xml; path = "FirstLightiOS/PrivacyInfo.xcprivacy"; sourceTree = "<group>"; }')
add(uid("bfassets"), f'{{isa = PBXBuildFile; fileRef = {uid("refassets")}; }}')
add(uid("bfpriv"), f'{{isa = PBXBuildFile; fileRef = {uid("refpriv")}; }}')
add(uid("resph"), f'{{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({uid("bfassets")}, {uid("bfpriv")}); runOnlyForDeploymentPostprocessing = 0; }}')
sh=[uid("ref"+p) for _,p,g in files if g=="shared"]
ih=[uid("ref"+p) for _,p,g in files if g=="ios"]+[uid("plist"), uid("refassets"), uid("refpriv")]
add(uid("gshared"), f'{{isa = PBXGroup; children = ({", ".join(sh)}); name = "Shared (Sources/FirstLight)"; sourceTree = "<group>"; }}')
add(uid("gios"), f'{{isa = PBXGroup; children = ({", ".join(ih)}); name = FirstLightiOS; sourceTree = "<group>"; }}')
add(uid("gprod"), f'{{isa = PBXGroup; children = ({uid("product")}, {uid("uitproduct")}); name = Products; sourceTree = "<group>"; }}')
add(uid("gmain"), f'{{isa = PBXGroup; children = ({uid("gios")}, {uid("gshared")}, {uid("uitgroup")}, {uid("gprod")}); sourceTree = "<group>"; }}')
common = 'CODE_SIGN_STYLE = Automatic; MARKETING_VERSION = 1.0; CURRENT_PROJECT_VERSION = 2; ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon; GENERATE_INFOPLIST_FILE = NO; INFOPLIST_FILE = FirstLightiOS/Info.plist; IPHONEOS_DEPLOYMENT_TARGET = 17.0; PRODUCT_BUNDLE_IDENTIFIER = app.firstlight.ios; PRODUCT_NAME = FirstLightiOS; SDKROOT = iphoneos; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator"; TARGETED_DEVICE_FAMILY = "1,2"; SWIFT_VERSION = 6.0; ENABLE_USER_SCRIPT_SANDBOXING = NO; SWIFT_STRICT_CONCURRENCY = complete;'
# The software-library rights gate (SoftwareGate.swift): FL_SOFTWARE_LIBRARY
# is the one flag, NO in every configuration; Info.plist carries it to the app
# as FLSoftwareLibrary. FL_SHIP_SOFTWARE_FILES decides whether the Integer
# BASIC ROM and the tape images are in the app: YES in Debug (so the Debug-only
# --software-library launch argument has something to load), and the flag
# itself in Release, so a default Release build ships neither.
common += ' FL_SOFTWARE_LIBRARY = NO;'
ship = {"Debug": 'FL_SHIP_SOFTWARE_FILES = YES;', "Release": 'FL_SHIP_SOFTWARE_FILES = "$(FL_SOFTWARE_LIBRARY)";'}
for cfg in ("Debug","Release"):
    add(uid("tcfg"+cfg), f'{{isa = XCBuildConfiguration; buildSettings = {{ {common} {ship[cfg]} }}; name = {cfg}; }}')
    extra = "ONLY_ACTIVE_ARCH = YES; SWIFT_OPTIMIZATION_LEVEL = \"-Onone\"; SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;" if cfg=="Debug" else "SWIFT_OPTIMIZATION_LEVEL = \"-O\";"
    add(uid("pcfg"+cfg), f'{{isa = XCBuildConfiguration; buildSettings = {{ {extra} CLANG_ENABLE_MODULES = YES; }}; name = {cfg}; }}')
add(uid("tlist"), f'{{isa = XCConfigurationList; buildConfigurations = ({uid("tcfgDebug")}, {uid("tcfgRelease")}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }}')
add(uid("plist2"), f'{{isa = XCConfigurationList; buildConfigurations = ({uid("pcfgDebug")}, {uid("pcfgRelease")}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }}')
add(uid("target"), f'{{isa = PBXNativeTarget; buildConfigurationList = {uid("tlist")}; buildPhases = ({uid("srcs")}, {uid("shell")}, {uid("fwk")}, {uid("resph")}, {uid("shellstrip")}); buildRules = (); dependencies = (); name = FirstLightiOS; packageProductDependencies = ({uid("pkgdep")}); productName = FirstLightiOS; productReference = {uid("product")}; productType = "com.apple.product-type.application"; }}')

# --- UI test target (drives the on-screen keyboard with injected taps) ---
UIT = "FirstLightiOSUITests/FirstLightiOSUITests.swift"
add(uid("uitref"), f'{{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = "{UIT}"; sourceTree = "<group>"; }}')
add(uid("uitbf"), f'{{isa = PBXBuildFile; fileRef = {uid("uitref")}; }}')
add(uid("uitproduct"), '{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = FirstLightiOSUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }')
add(uid("uitgroup"), f'{{isa = PBXGroup; children = ({uid("uitref")}); name = FirstLightiOSUITests; sourceTree = "<group>"; }}')
add(uid("uitsrcs"), f'{{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({uid("uitbf")}); runOnlyForDeploymentPostprocessing = 0; }}')
add(uid("uitfwk"), '{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }')
add(uid("uitres"), '{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }')
add(uid("uitproxy"), f'{{isa = PBXContainerItemProxy; containerPortal = {uid("proj")}; proxyType = 1; remoteGlobalIDString = {uid("target")}; remoteInfo = FirstLightiOS; }}')
add(uid("uitdep"), f'{{isa = PBXTargetDependency; target = {uid("target")}; targetProxy = {uid("uitproxy")}; }}')
uicommon = 'GENERATE_INFOPLIST_FILE = YES; IPHONEOS_DEPLOYMENT_TARGET = 17.0; PRODUCT_BUNDLE_IDENTIFIER = app.firstlight.ios.uitests; PRODUCT_NAME = "$(TARGET_NAME)"; SDKROOT = iphoneos; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator"; TARGETED_DEVICE_FAMILY = "1,2"; SWIFT_VERSION = 6.0; TEST_TARGET_NAME = FirstLightiOS; CODE_SIGN_STYLE = Automatic;'
for cfg in ("Debug","Release"):
    add(uid("uitcfg"+cfg), f'{{isa = XCBuildConfiguration; buildSettings = {{ {uicommon} }}; name = {cfg}; }}')
add(uid("uitlist"), f'{{isa = XCConfigurationList; buildConfigurations = ({uid("uitcfgDebug")}, {uid("uitcfgRelease")}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }}')
add(uid("uittarget"), f'{{isa = PBXNativeTarget; buildConfigurationList = {uid("uitlist")}; buildPhases = ({uid("uitsrcs")}, {uid("uitfwk")}, {uid("uitres")}); buildRules = (); dependencies = ({uid("uitdep")}); name = FirstLightiOSUITests; productName = FirstLightiOSUITests; productReference = {uid("uitproduct")}; productType = "com.apple.product-type.bundle.ui-testing"; }}')
add(uid("proj"), f'{{isa = PBXProject; attributes = {{ BuildIndependentTargetsInParallel = 1; LastUpgradeCheck = 2700; }}; buildConfigurationList = {uid("plist2")}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en, Base); mainGroup = {uid("gmain")}; packageReferences = ({uid("pkgref")}); productRefGroup = {uid("gprod")}; projectDirPath = ""; projectRoot = ""; targets = ({uid("target")}, {uid("uittarget")}); }}')
out = "// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {\n\t};\n\tobjectVersion = 60;\n\tobjects = {\n" + "\n".join(objs) + f"\n\t}};\n\trootObject = {uid('proj')};\n}}\n"
os.makedirs("FirstLightiOS.xcodeproj", exist_ok=True)
open("FirstLightiOS.xcodeproj/project.pbxproj","w").write(out)

# Shared scheme so `xcodebuild -scheme FirstLightiOS` and Product > Archive work
# from a fresh clone (Archive uses the Release configuration).
tid = uid("target")
ref = f'<BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{tid}" BuildableName = "FirstLightiOS.app" BlueprintName = "FirstLightiOS" ReferencedContainer = "container:FirstLightiOS.xcodeproj"></BuildableReference>'
uiref = f'<BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{uid("uittarget")}" BuildableName = "FirstLightiOSUITests.xctest" BlueprintName = "FirstLightiOSUITests" ReferencedContainer = "container:FirstLightiOS.xcodeproj"></BuildableReference>'
scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "2700" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">{ref}</BuildActionEntry>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "NO" buildForProfiling = "NO" buildForArchiving = "NO" buildForAnalyzing = "NO">{uiref}</BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES"><Testables><TestableReference skipped = "NO">{uiref}</TestableReference></Testables></TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">{ref}</BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">{ref}</BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug"></AnalyzeAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES"></ArchiveAction>
</Scheme>
'''
sd = "FirstLightiOS.xcodeproj/xcshareddata/xcschemes"
os.makedirs(sd, exist_ok=True)
open(sd + "/FirstLightiOS.xcscheme", "w").write(scheme)
