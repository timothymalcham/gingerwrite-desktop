#!/usr/bin/env python3
"""Generate the checked-in Xcode project using only the Python standard library."""

import hashlib
import re
from pathlib import Path
from xml.etree import ElementTree

REPOSITORY_ROOT = Path(__file__).resolve().parent.parent
PROJECT_DIRECTORY = REPOSITORY_ROOT / "Gingerwrite.xcodeproj"
project_objects = {}


def object_id(name):
    """Keep object IDs stable across regeneration and source-file additions."""
    return hashlib.sha1(name.encode()).hexdigest()[:24].upper()


def add_object(name, attributes):
    identifier = object_id(name)
    project_objects[identifier] = attributes
    return identifier


def serialize_project_value(value, depth=0):
    """Render the dictionaries, lists, and strings used by an OpenStep project."""
    indentation = "    " * depth
    child_indentation = "    " * (depth + 1)
    if isinstance(value, dict):
        if not value:
            return "{}"
        entries = [
            f"{child_indentation}{key} = {serialize_project_value(item, depth + 1)};"
            for key, item in value.items()
        ]
        return "{\n" + "\n".join(entries) + f"\n{indentation}}}"
    if isinstance(value, list):
        if not value:
            return "()"
        entries = [
            f"{child_indentation}{serialize_project_value(item, depth + 1)},"
            for item in value
        ]
        return "(\n" + "\n".join(entries) + f"\n{indentation})"
    if re.fullmatch(r"[A-Za-z0-9_./]+", value):
        return value
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def add_source_files(paths, target_name):
    file_references = []
    build_files = []
    for path in paths:
        relative_path = str(path.relative_to(REPOSITORY_ROOT))
        file_reference = add_object(relative_path, {
            "isa": "PBXFileReference",
            "lastKnownFileType": "sourcecode.swift",
            "path": relative_path,
            "sourceTree": "SOURCE_ROOT",
        })
        file_references.append(file_reference)
        build_files.append(add_object(target_name + relative_path, {
            "isa": "PBXBuildFile",
            "fileRef": file_reference,
        }))
    return file_references, build_files


def add_build_phase(name, phase_type, files):
    return add_object(name, {
        "isa": phase_type,
        "buildActionMask": "2147483647",
        "files": files,
        "runOnlyForDeploymentPostprocessing": "0",
    })


def add_configurations(name, settings):
    configurations = []
    for mode in ["Debug", "Release"]:
        build_settings = dict(settings)
        build_settings["SWIFT_OPTIMIZATION_LEVEL"] = "-Onone" if mode == "Debug" else "-O"
        if mode == "Debug":
            build_settings["ENABLE_TESTABILITY"] = "YES"
        configurations.append(add_object(name + mode, {
            "isa": "XCBuildConfiguration",
            "name": mode,
            "buildSettings": build_settings,
        }))
    return add_object(name + "configs", {
        "isa": "XCConfigurationList",
        "buildConfigurations": configurations,
        "defaultConfigurationIsVisible": "0",
        "defaultConfigurationName": "Release",
    })


def add_buildable_reference(parent, target_id, product_name):
    ElementTree.SubElement(parent, "BuildableReference", {
        "BuildableIdentifier": "primary",
        "BlueprintIdentifier": target_id,
        "BuildableName": product_name,
        "BlueprintName": product_name.split(".")[0],
        "ReferencedContainer": "container:Gingerwrite.xcodeproj",
    })


# Source references and products.
source_paths = sorted((REPOSITORY_ROOT / "Sources/Gingerwrite").rglob("*.swift"))
test_paths = sorted((REPOSITORY_ROOT / "Tests/GingerwriteTests").glob("*.swift"))
source_references, source_build_files = add_source_files(source_paths, "app")
test_references, test_build_files = add_source_files(test_paths, "test")
font_reference = add_object("fonts", {
    "isa": "PBXFileReference",
    "lastKnownFileType": "folder",
    "path": "Sources/Gingerwrite/Resources/Fonts",
    "sourceTree": "SOURCE_ROOT",
})
font_build_file = add_object("fontbuild", {
    "isa": "PBXBuildFile",
    "fileRef": font_reference,
})
app_product = add_object("product", {
    "isa": "PBXFileReference",
    "explicitFileType": "wrapper.application",
    "path": "Gingerwrite.app",
    "sourceTree": "BUILT_PRODUCTS_DIR",
})
test_product = add_object("testproduct", {
    "isa": "PBXFileReference",
    "explicitFileType": "wrapper.cfbundle",
    "path": "GingerwriteTests.xctest",
    "sourceTree": "BUILT_PRODUCTS_DIR",
})
products_group = add_object("products", {
    "isa": "PBXGroup",
    "name": "Products",
    "children": [app_product, test_product],
    "sourceTree": "<group>",
})
main_group = add_object("main", {
    "isa": "PBXGroup",
    "children": source_references + test_references + [font_reference, products_group],
    "sourceTree": "<group>",
})

# Build phases and configuration settings.
app_sources_phase = add_build_phase("sources", "PBXSourcesBuildPhase", source_build_files)
app_resources_phase = add_build_phase("resources", "PBXResourcesBuildPhase", [font_build_file])
app_frameworks_phase = add_build_phase("frameworks", "PBXFrameworksBuildPhase", [])
test_sources_phase = add_build_phase("testSources", "PBXSourcesBuildPhase", test_build_files)
test_frameworks_phase = add_build_phase("testFrameworks", "PBXFrameworksBuildPhase", [])
project_configurations = add_configurations("project", {
    "MACOSX_DEPLOYMENT_TARGET": "15.0",
    "SDKROOT": "macosx",
    "SWIFT_VERSION": "5.0",
    "CLANG_ENABLE_MODULES": "YES",
    "CODE_SIGN_IDENTITY": "-",
    "CODE_SIGN_STYLE": "Automatic",
    "SWIFT_STRICT_CONCURRENCY": "complete",
})
app_configurations = add_configurations("app", {
    "PRODUCT_BUNDLE_IDENTIFIER": "app.gingerwrite.desktop",
    "PRODUCT_NAME": "Gingerwrite",
    "GENERATE_INFOPLIST_FILE": "YES",
    "INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.productivity",
    "INFOPLIST_KEY_CFBundleDisplayName": "Gingerwrite",
    "MARKETING_VERSION": "0.1.0",
    "CURRENT_PROJECT_VERSION": "1",
    "OTHER_LDFLAGS": "-lsqlite3",
    "ENABLE_HARDENED_RUNTIME": "YES",
    "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/../Frameworks",
})
test_configurations = add_configurations("tests", {
    "PRODUCT_BUNDLE_IDENTIFIER": "app.gingerwrite.desktop.tests",
    "PRODUCT_NAME": "GingerwriteTests",
    "GENERATE_INFOPLIST_FILE": "YES",
    "TEST_HOST": "$(BUILT_PRODUCTS_DIR)/Gingerwrite.app/Contents/MacOS/Gingerwrite",
    "BUNDLE_LOADER": "$(TEST_HOST)",
    "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/../Frameworks @loader_path/../Frameworks",
})

# The test bundle runs inside the app target.
target_proxy = add_object("proxy", {
    "isa": "PBXContainerItemProxy",
    "containerPortal": object_id("project"),
    "proxyType": "1",
    "remoteGlobalIDString": object_id("target"),
    "remoteInfo": "Gingerwrite",
})
test_dependency = add_object("dependency", {
    "isa": "PBXTargetDependency",
    "target": object_id("target"),
    "targetProxy": target_proxy,
})
app_target = add_object("target", {
    "isa": "PBXNativeTarget",
    "buildConfigurationList": app_configurations,
    "buildPhases": [app_sources_phase, app_frameworks_phase, app_resources_phase],
    "buildRules": [],
    "dependencies": [],
    "name": "Gingerwrite",
    "productName": "Gingerwrite",
    "productReference": app_product,
    "productType": "com.apple.product-type.application",
})
test_target = add_object("testtarget", {
    "isa": "PBXNativeTarget",
    "buildConfigurationList": test_configurations,
    "buildPhases": [test_sources_phase, test_frameworks_phase],
    "buildRules": [],
    "dependencies": [test_dependency],
    "name": "GingerwriteTests",
    "productName": "GingerwriteTests",
    "productReference": test_product,
    "productType": "com.apple.product-type.bundle.unit-test",
})
project = add_object("project", {
    "isa": "PBXProject",
    "attributes": {"LastUpgradeCheck": "2660"},
    "buildConfigurationList": project_configurations,
    "compatibilityVersion": "Xcode 14.0",
    "developmentRegion": "en",
    "knownRegions": ["en", "Base"],
    "mainGroup": main_group,
    "productRefGroup": products_group,
    "projectDirPath": "",
    "projectRoot": "",
    "targets": [app_target, test_target],
})
PROJECT_DIRECTORY.mkdir(exist_ok=True)
project_file = {
    "archiveVersion": "1",
    "classes": {},
    "objectVersion": "56",
    "objects": project_objects,
    "rootObject": project,
}
(PROJECT_DIRECTORY / "project.pbxproj").write_text(
    "// !$*UTF8*$!\n" + serialize_project_value(project_file) + "\n"
)


# Shared scheme: build, test, launch, profile, analyze, and archive.
scheme = ElementTree.Element("Scheme", {"LastUpgradeVersion": "2660", "version": "1.3"})
build_action = ElementTree.SubElement(scheme, "BuildAction", {
    "parallelizeBuildables": "YES",
    "buildImplicitDependencies": "YES",
})
build_entries = ElementTree.SubElement(build_action, "BuildActionEntries")
build_entry = ElementTree.SubElement(build_entries, "BuildActionEntry", {
    "buildForTesting": "YES",
    "buildForRunning": "YES",
    "buildForProfiling": "YES",
    "buildForArchiving": "YES",
    "buildForAnalyzing": "YES",
})
add_buildable_reference(build_entry, app_target, "Gingerwrite.app")
debugger_settings = {
    "buildConfiguration": "Debug",
    "selectedDebuggerIdentifier": "Xcode.DebuggerFoundation.Debugger.LLDB",
    "selectedLauncherIdentifier": "Xcode.IDEFoundation.Launcher.LLDB",
}
test_action = ElementTree.SubElement(scheme, "TestAction", {
    **debugger_settings,
    "shouldUseLaunchSchemeArgsEnv": "YES",
})
testables = ElementTree.SubElement(test_action, "Testables")
testable = ElementTree.SubElement(testables, "TestableReference", {"skipped": "NO"})
add_buildable_reference(testable, test_target, "GingerwriteTests.xctest")
launch_action = ElementTree.SubElement(scheme, "LaunchAction", {
    **debugger_settings,
    "launchStyle": "0",
    "useCustomWorkingDirectory": "NO",
    "ignoresPersistentStateOnLaunch": "NO",
    "debugDocumentVersioning": "YES",
    "debugServiceExtension": "internal",
    "allowLocationSimulation": "YES",
})
launch_product = ElementTree.SubElement(launch_action, "BuildableProductRunnable", {"runnableDebuggingMode": "0"})
add_buildable_reference(launch_product, app_target, "Gingerwrite.app")
profile_action = ElementTree.SubElement(scheme, "ProfileAction", {
    "buildConfiguration": "Release",
    "shouldUseLaunchSchemeArgsEnv": "YES",
    "savedToolIdentifier": "",
    "useCustomWorkingDirectory": "NO",
    "debugDocumentVersioning": "YES",
})
profile_product = ElementTree.SubElement(profile_action, "BuildableProductRunnable", {"runnableDebuggingMode": "0"})
add_buildable_reference(profile_product, app_target, "Gingerwrite.app")
ElementTree.SubElement(scheme, "AnalyzeAction", {"buildConfiguration": "Debug"})
ElementTree.SubElement(scheme, "ArchiveAction", {"buildConfiguration": "Release", "revealArchiveInOrganizer": "YES"})
ElementTree.indent(scheme, space="    ")
scheme_path = PROJECT_DIRECTORY / "xcshareddata/xcschemes/Gingerwrite.xcscheme"
scheme_path.parent.mkdir(parents=True, exist_ok=True)
scheme_path.write_text('<?xml version="1.0" encoding="UTF-8"?>\n' + ElementTree.tostring(scheme, encoding="unicode") + "\n")
