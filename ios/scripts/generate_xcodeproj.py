#!/usr/bin/env python3
"""Deterministic Xcode project (.xcodeproj) generator for MyTesla iOS app."""

from __future__ import annotations

import hashlib
from pathlib import Path

IOS_ROOT = Path(__file__).resolve().parent.parent
SRC_ROOT = IOS_ROOT / "MyTesla"
PROJ_DIR = IOS_ROOT / "MyTesla.xcodeproj"
SCHEME_DIR = PROJ_DIR / "xcshareddata" / "xcschemes"


def uid(label: str) -> str:
    return hashlib.sha1(f"mytesla:{label}".encode("utf-8")).hexdigest()[:24].upper()


def generate() -> None:
    swift_files = sorted(p for p in SRC_ROOT.rglob("*.swift") if p.is_file())
    if not swift_files:
        raise RuntimeError(f"No Swift files found in {SRC_ROOT}")

    # Deterministic IDs
    id_project = uid("PBXProject")
    id_main_group = uid("PBXGroup:main")
    id_src_group = uid("PBXGroup:MyTesla")
    id_products_group = uid("PBXGroup:Products")
    id_app_product = uid("PBXFileReference:MyTesla.app")
    id_assets_ref = uid("PBXFileReference:Assets.xcassets")
    id_assets_build = uid("PBXBuildFile:Assets.xcassets")
    id_plist_ref = uid("PBXFileReference:Info.plist")
    id_target = uid("PBXNativeTarget:MyTesla")
    id_sources_phase = uid("PBXSourcesBuildPhase")
    id_resources_phase = uid("PBXResourcesBuildPhase")
    id_frameworks_phase = uid("PBXFrameworksBuildPhase")
    id_proj_cfg_list = uid("XCConfigurationList:project")
    id_tgt_cfg_list = uid("XCConfigurationList:target")
    id_proj_debug = uid("XCBuildConfiguration:project:Debug")
    id_proj_release = uid("XCBuildConfiguration:project:Release")
    id_tgt_debug = uid("XCBuildConfiguration:target:Debug")
    id_tgt_release = uid("XCBuildConfiguration:target:Release")
    id_base_xcconfig = uid("PBXFileReference:Config/Base.xcconfig")
    id_config_group = uid("PBXGroup:Config")

    # Build directory tree groups under SRC_ROOT
    group_children: dict[Path, list[tuple[str, str]]] = {SRC_ROOT: []}
    file_refs_lines: list[str] = []
    build_files_lines: list[str] = []
    source_build_ids: list[str] = []

    def ensure_dir_group(d: Path) -> str:
        if d in group_children:
            return uid(f"PBXGroup:{d.relative_to(IOS_ROOT)}")
        parent_id = ensure_dir_group(d.parent)
        gid = uid(f"PBXGroup:{d.relative_to(IOS_ROOT)}")
        group_children[d] = []
        group_children[d.parent].append((gid, d.name))
        return gid

    # Add Assets.xcassets and Info.plist to root group
    group_children[SRC_ROOT].append((id_assets_ref, "Assets.xcassets"))
    group_children[SRC_ROOT].append((id_plist_ref, "Info.plist"))

    file_refs_lines.append(
        f'\t\t{id_app_product} /* MyTesla.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = MyTesla.app; sourceTree = BUILT_PRODUCTS_DIR; }};'
    )
    file_refs_lines.append(
        f'\t\t{id_assets_ref} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = "<group>"; }};'
    )
    file_refs_lines.append(
        f'\t\t{id_plist_ref} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; }};'
    )
    file_refs_lines.append(
        f'\t\t{id_base_xcconfig} /* Base.xcconfig */ = {{isa = PBXFileReference; lastKnownFileType = text.xcconfig; name = Base.xcconfig; path = Base.xcconfig; sourceTree = "<group>"; }};'
    )
    build_files_lines.append(
        f'\t\t{id_assets_build} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {id_assets_ref} /* Assets.xcassets */; }};'
    )

    for sf in swift_files:
        rel_ios = sf.relative_to(IOS_ROOT).as_posix()
        fid = uid(f"PBXFileReference:{rel_ios}")
        bid = uid(f"PBXBuildFile:{rel_ios}")
        ensure_dir_group(sf.parent)
        group_children[sf.parent].append((fid, sf.name))
        file_refs_lines.append(
            f'\t\t{fid} /* {sf.name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = "{sf.name}"; sourceTree = "<group>"; }};'
        )
        build_files_lines.append(
            f'\t\t{bid} /* {sf.name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fid} /* {sf.name} */; }};'
        )
        source_build_ids.append((bid, sf.name))

    group_lines: list[str] = []
    # Main group
    group_lines.append(
        f"""\t\t{id_main_group} = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{id_config_group} /* Config */,
\t\t\t\t{id_src_group} /* MyTesla */,
\t\t\t\t{id_products_group} /* Products */,
\t\t\t);
\t\t\tsourceTree = "<group>";
\t\t}};"""
    )
    # Config group
    group_lines.append(
        f"""\t\t{id_config_group} /* Config */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{id_base_xcconfig} /* Base.xcconfig */,
\t\t\t);
\t\t\tpath = Config;
\t\t\tsourceTree = "<group>";
\t\t}};"""
    )
    # Products group
    group_lines.append(
        f"""\t\t{id_products_group} /* Products */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{id_app_product} /* MyTesla.app */,
\t\t\t);
\t\t\tname = Products;
\t\t\tsourceTree = "<group>";
\t\t}};"""
    )

    for d in sorted(group_children.keys(), key=lambda p: p.as_posix()):
        gid = uid(f"PBXGroup:{d.relative_to(IOS_ROOT)}") if d != SRC_ROOT else id_src_group
        children_str = "\n".join(f"\t\t\t\t{cid} /* {cname} */," for cid, cname in group_children[d])
        group_lines.append(
            f"""\t\t{gid} /* {d.name} */ = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
{children_str}
\t\t\t);
\t\t\tpath = "{d.name}";
\t\t\tsourceTree = "<group>";
\t\t}};"""
        )

    sources_entries = "\n".join(f"\t\t\t\t{bid} /* {name} in Sources */," for bid, name in source_build_ids)

    pbxproj = f"""// !$*UTF8*$!
{{
\tarchiveVersion = 1;
\tclasses = {{
\t}};
\tobjectVersion = 56;
\tobjects = {{

/* Begin PBXBuildFile section */
{chr(10).join(build_files_lines)}
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
{chr(10).join(file_refs_lines)}
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
\t\t{id_frameworks_phase} /* Frameworks */ = {{
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
{chr(10).join(group_lines)}
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
\t\t{id_target} /* MyTesla */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {id_tgt_cfg_list} /* Build configuration list for PBXNativeTarget "MyTesla" */;
\t\t\tbuildPhases = (
\t\t\t\t{id_sources_phase} /* Sources */,
\t\t\t\t{id_frameworks_phase} /* Frameworks */,
\t\t\t\t{id_resources_phase} /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tname = MyTesla;
\t\t\tproductName = MyTesla;
\t\t\tproductReference = {id_app_product} /* MyTesla.app */;
\t\t\tproductType = "com.apple.product-type.application";
\t\t}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
\t\t{id_project} /* Project object */ = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastUpgradeCheck = 1540;
\t\t\t\tTargetAttributes = {{
\t\t\t\t\t{id_target} = {{
\t\t\t\t\t\tCreatedOnToolsVersion = 15.4;
\t\t\t\t\t}};
\t\t\t\t}};
\t\t\t}};
\t\t\tbuildConfigurationList = {id_proj_cfg_list} /* Build configuration list for PBXProject "MyTesla" */;
\t\t\tcompatibilityVersion = "Xcode 15.0";
\t\t\tdevelopmentRegion = zh_CN;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t\tzh_CN,
\t\t\t\tBase,
\t\t\t);
\t\t\tmainGroup = {id_main_group};
\t\t\tproductRefGroup = {id_products_group} /* Products */;
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t{id_target} /* MyTesla */,
\t\t\t);
\t\t}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
\t\t{id_resources_phase} /* Resources */ = {{
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t\t{id_assets_build} /* Assets.xcassets in Resources */,
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
\t\t{id_sources_phase} /* Sources */ = {{
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
{sources_entries}
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
\t\t{id_proj_debug} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCLANG_ENABLE_OBJC_ARC = YES;
\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;
\t\t\t\tENABLE_TESTABILITY = YES;
\t\t\t\tGCC_OPTIMIZATION_LEVEL = 0;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tONLY_ACTIVE_ARCH = YES;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG $(inherited)";
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";
\t\t\t}};
\t\t\tname = Debug;
\t\t}};
\t\t{id_proj_release} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCLANG_ENABLE_OBJC_ARC = YES;
\t\t\t\tDEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_COMPILATION_MODE = wholemodule;
\t\t\t}};
\t\t\tname = Release;
\t\t}};
\t\t{id_tgt_debug} /* Debug */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbaseConfigurationReference = {id_base_xcconfig} /* Base.xcconfig */;
\t\t\tbuildSettings = {{
\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tENABLE_PREVIEWS = YES;
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tINFOPLIST_FILE = MyTesla/Info.plist;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0.0;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = 1;
\t\t\t}};
\t\t\tname = Debug;
\t\t}};
\t\t{id_tgt_release} /* Release */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbaseConfigurationReference = {id_base_xcconfig} /* Base.xcconfig */;
\t\t\tbuildSettings = {{
\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
\t\t\t\tASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tGENERATE_INFOPLIST_FILE = NO;
\t\t\t\tINFOPLIST_FILE = MyTesla/Info.plist;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t);
\t\t\t\tMARKETING_VERSION = 1.0.0;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tSUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t\tTARGETED_DEVICE_FAMILY = 1;
\t\t\t}};
\t\t\tname = Release;
\t\t}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
\t\t{id_proj_cfg_list} /* Build configuration list for PBXProject "MyTesla" */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{id_proj_debug} /* Debug */,
\t\t\t\t{id_proj_release} /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
\t\t{id_tgt_cfg_list} /* Build configuration list for PBXNativeTarget "MyTesla" */ = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{id_tgt_debug} /* Debug */,
\t\t\t\t{id_tgt_release} /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
/* End XCConfigurationList section */
\t}};
\trootObject = {id_project} /* Project object */;
}}
"""

    scheme = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1540"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{id_target}"
               BuildableName = "MyTesla.app"
               BlueprintName = "MyTesla"
               ReferencedContainer = "container:MyTesla.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{id_target}"
            BuildableName = "MyTesla.app"
            BlueprintName = "MyTesla"
            ReferencedContainer = "container:MyTesla.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""

    PROJ_DIR.mkdir(parents=True, exist_ok=True)
    SCHEME_DIR.mkdir(parents=True, exist_ok=True)
    (PROJ_DIR / "project.pbxproj").write_text(pbxproj, encoding="utf-8")
    (SCHEME_DIR / "MyTesla.xcscheme").write_text(scheme, encoding="utf-8")
    print(f"Generated {PROJ_DIR} with {len(swift_files)} Swift source files.")


if __name__ == "__main__":
    generate()
