#!/usr/bin/env python3
"""Generates FirstLightiOS.xcodeproj (no XcodeGen in this repo).
Shared Mac/iOS sources are referenced in place from ../Sources/FirstLight;
Apple1Core comes in as the local package at the repo root."""
import os, hashlib
os.chdir(os.path.dirname(os.path.abspath(__file__)))
SHARED = ["MachineController","LiveMemory","SoundEngine","GlyphFont","StateShim","ResourceBundle",
          "Tapes","BASICDialect","Tutorial","Programs","TapeText","TapeDecoder","TapeVerifier",
          "FailureVerifier","Disassembler","ZPExperiment","TerminalView","KeyboardView",
          # the Mac board, shared as-is (ACI card art is compiled out on iOS)
          "BoardView","BoardLayers","BoardFootprints","BoardPassives","ChipViews","PortViews","TouchedPart",
          # the Mac bench scene: wood workbench, Sanyo monitor with knobs, tube + collapse
          "Workbench","MonitorView",
          # the Mac welcome card and guided-tour panel
          "Welcome",
          # the iOS settings sheet's saved switches (UserDefaults keys)
          "BenchSettings",
          "TapeLoadingToast"]
IOS = ["FirstLightiOSApp","IOSRootView","KeyboardPage","BoardPageHost","PartsShelf","CreditsView","HardwareKeyCapture",
       "FoldLayout","SoftwareSheet","SettingsSheet","ControlPanel","BenchDeck"]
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
# A flat, resources-only folder (the shape of Apple's Settings.bundle): files at
# its root, no Info.plist, no signature of its own, sealed only by the app's
# signature. The shared lookups try "Resources" first and then the bundle root.
# An older build's Info.plist or Resources/ folder is removed (not signed yet).
RES="$B"
mkdir -p "$RES"
rm -rf "$B/Info.plist" "$B/Resources"
# Only what First Light may ship: three tapes and Microsoft's 6502 BASIC
# (Tools/msbasic), all with an MIT license, their license texts, and the board drawn for this app (Tools/drawboard.swift). Apple's
# Integer BASIC and cassette interface ROMs are in the SwiftPM Apple1Software
# target, which this app does not link. The last phase checks the result, and
# fails on leftovers of an older build (then clean the build folder).
mkdir -p "$RES/Tapes" "$RES/Licenses"
for t in fifteen-puzzle mandelbrot-65 microchess; do
  cp -p "$SRCROOT/../Sources/FirstLight/Resources/Tapes/$t.bin" "$RES/Tapes/$t.bin"
  cp -p "$SRCROOT/Licenses/$t.txt" "$RES/Licenses/$t.txt"
done
cp -p "$SRCROOT/Tapes/microsoft-basic.bin" "$RES/Tapes/microsoft-basic.bin"
cp -p "$SRCROOT/Licenses/microsoft-basic.txt" "$RES/Licenses/microsoft-basic.txt"
for f in board-copper board-silk board-power; do
  cp -p "$SRCROOT/BoardArt/$f.png" "$RES/$f.png"
done
case "$PLATFORM_NAME" in
  iphonesimulator) MIN=-mios-simulator-version-min=17.0 ;;
  *) MIN=-mios-version-min=17.0 ;;
esac
xcrun -sdk "$PLATFORM_NAME" metal $MIN -c "$SRCROOT/../Shaders/CRT.metal" -o "$DERIVED_FILE_DIR/CRT.air"
xcrun -sdk "$PLATFORM_NAME" metallib "$DERIVED_FILE_DIR/CRT.air" -o "$RES/CRT.metallib"
'''
esc = script.replace('\\','\\\\').replace('"','\\"').replace('\n','\\n')
add(uid("shell"), f'{{isa = PBXShellScriptBuildPhase; buildActionMask = 2147483647; files = (); inputPaths = ("$(SRCROOT)/../Shaders/CRT.metal", "$(SRCROOT)/BoardArt/board-copper.png", "$(SRCROOT)/BoardArt/board-silk.png", "$(SRCROOT)/BoardArt/board-power.png"); name = "Licensed tapes + board art + CRT metallib (iOS)"; outputPaths = ("$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/first-light_FirstLight.bundle/CRT.metallib"); runOnlyForDeploymentPostprocessing = 0; shellPath = /bin/sh; shellScript = "{esc}"; }}')
# Last phase: a pure ASSERTION, it never deletes (that would break the signature
# Xcode already put on the package bundle: "a sealed resource is missing").
# It fails the build if the app holds a ROM, tape or picture that is not on the
# list. The input paths order it after the copy of Apple1Core's bundle and
# after the phase above; it runs every build. iOS target only.
assertion = r'''set -e
APP="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
RES="$APP/first-light_FirstLight.bundle"
HAVE=$(cd "$APP" && find . -name '*.bin' -print -o -path './first-light_*' \( -name '*.txt' -o -name '*.png' -o -name '*.jpg' \) -print | LC_ALL=C sort)
WANT=$(printf '%s\n' \
  ./first-light_Apple1Core.bundle/ROMs/charrom2513.bin \
  ./first-light_Apple1Core.bundle/ROMs/wozmon.bin \
  ./first-light_FirstLight.bundle/Licenses/fifteen-puzzle.txt \
  ./first-light_FirstLight.bundle/Licenses/mandelbrot-65.txt \
  ./first-light_FirstLight.bundle/Licenses/microchess.txt \
  ./first-light_FirstLight.bundle/Licenses/microsoft-basic.txt \
  ./first-light_FirstLight.bundle/Tapes/fifteen-puzzle.bin \
  ./first-light_FirstLight.bundle/Tapes/mandelbrot-65.bin \
  ./first-light_FirstLight.bundle/Tapes/microchess.bin \
  ./first-light_FirstLight.bundle/Tapes/microsoft-basic.bin \
  ./first-light_FirstLight.bundle/board-copper.png \
  ./first-light_FirstLight.bundle/board-power.png \
  ./first-light_FirstLight.bundle/board-silk.png)
if [ "$HAVE" != "$WANT" ]; then
  echo "error: content check: the app does not hold exactly the allowed ROMs, tapes and pictures (an old build folder? clean it). It holds:"
  echo "$HAVE"
  exit 1
fi
for f in board-copper board-silk board-power; do
  cmp -s "$SRCROOT/BoardArt/$f.png" "$RES/$f.png" || { echo "error: content check: $f.png is not First Light's own drawing"; exit 1; }
done
echo "content check: only licensed content in the app (checked, nothing removed)"
'''
esc2 = assertion.replace('\\','\\\\').replace('"','\\"').replace('\n','\\n')
add(uid("shellstrip"), f'{{isa = PBXShellScriptBuildPhase; alwaysOutOfDate = 1; buildActionMask = 2147483647; files = (); inputPaths = ("$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/first-light_Apple1Core.bundle", "$(TARGET_BUILD_DIR)/$(UNLOCALIZED_RESOURCES_FOLDER_PATH)/first-light_FirstLight.bundle/CRT.metallib"); name = "Content check: only licensed content (iOS)"; outputPaths = (); runOnlyForDeploymentPostprocessing = 0; shellPath = /bin/sh; shellScript = "{esc2}"; }}')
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
common = 'CODE_SIGN_STYLE = Automatic; MARKETING_VERSION = 1.0; CURRENT_PROJECT_VERSION = 10; ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon; GENERATE_INFOPLIST_FILE = NO; INFOPLIST_FILE = FirstLightiOS/Info.plist; IPHONEOS_DEPLOYMENT_TARGET = 17.0; PRODUCT_BUNDLE_IDENTIFIER = app.firstlight.ios; PRODUCT_NAME = FirstLightiOS; SDKROOT = iphoneos; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator"; TARGETED_DEVICE_FAMILY = "1,2"; SWIFT_VERSION = 6.0; ENABLE_USER_SCRIPT_SANDBOXING = NO; SWIFT_STRICT_CONCURRENCY = complete;'
for cfg in ("Debug","Release"):
    add(uid("tcfg"+cfg), f'{{isa = XCBuildConfiguration; buildSettings = {{ {common} }}; name = {cfg}; }}')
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
