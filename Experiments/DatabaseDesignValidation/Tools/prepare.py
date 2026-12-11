#!/usr/bin/env python3
"""Prepare an isolated Xcode XCTest project from the checked-in design and fixtures."""

import argparse
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
DESIGN = ROOT.parents[1] / "Docs" / "mobile_wechat_database_design_field_comments.md"
GRDB_TAG = "v7.12.0"
GRDB_REVISION = "92a554cd0d5e8d67cb18993c6054e73fe42c066c"
CIPHER_VERSION = "4.11.0"
CIPHER_SHA256 = "4a2ec7b682cd9a8724c2da7d1a2c94e0ecfc8d610f8604cac3bb1dd7c23b7db6"


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def exact(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f"Expected one match for {old!r}")
    return text.replace(old, new)


def cipher_manifest(grdb_manifest):
    manifest = exact(
        grdb_manifest,
        '//dependencies.append(.package(url: "https://github.com/sqlcipher/SQLCipher.swift.git", from: "4.11.0"))',
        'dependencies.append(.package(path: "../SQLCipher.swift"))',
    )
    for line in (
        'cSettings.append(.define("SQLITE_HAS_CODEC"))',
        'swiftSettings.append(.define("SQLITE_HAS_CODEC"))',
        'swiftSettings.append(.define("SQLCipher"))',
    ):
        manifest = exact(manifest, "//" + line, line)
    manifest = exact(manifest, '        .library(name: "GRDBSQLite", targets: ["GRDBSQLite"]),\n', "")
    manifest = exact(manifest, '''        .systemLibrary(
            name: "GRDBSQLite",
            providers: [.apt(["libsqlite3-dev"])]),
''', "")
    manifest = exact(manifest, '                .target(name: "GRDBSQLite"),\n', "")
    return exact(
        manifest,
        '''        //.target(
        //    name: "GRDBSQLCipher",
        //    dependencies: [.product(name: "SQLCipher", package: "SQLCipher.swift")]
        //),''',
        '''        .target(
            name: "GRDBSQLCipher",
            dependencies: [.product(name: "SQLCipher", package: "SQLCipher.swift")]
        ),''',
    ).replace(
        '''                //.product(name: "SQLCipher", package: "SQLCipher.swift"),
                //.target(name: "GRDBSQLCipher"),''',
        '''                .product(name: "SQLCipher", package: "SQLCipher.swift"),
                .target(name: "GRDBSQLCipher"),''',
    )


def prepare_grdb(destination, backend):
    checkout = destination / "Dependencies" / "GRDB.swift"
    checkout.parent.mkdir(parents=True, exist_ok=True)
    if not checkout.exists():
        with tempfile.TemporaryDirectory(dir=checkout.parent) as temporary:
            staging = Path(temporary) / "checkout"
            run("git", "clone", "--depth", "1", "--branch", GRDB_TAG,
                "https://github.com/groue/GRDB.swift.git", str(staging))
            verify_grdb_revision(staging)
            staging.rename(checkout)
    verify_grdb_revision(checkout)
    original = run("git", "-C", str(checkout), "show", "HEAD:Package.swift",
                   capture_output=True, text=True).stdout
    manifest = original if backend == "plain" else cipher_manifest(original)
    path = checkout / "Package.swift"
    if path.read_text() != manifest:
        path.write_text(manifest)


def verify_grdb_revision(checkout):
    revision = run("git", "-C", str(checkout), "rev-parse", "HEAD",
                   capture_output=True, text=True).stdout.strip()
    if revision != GRDB_REVISION:
        raise ValueError(f"Expected GRDB {GRDB_TAG} at {GRDB_REVISION}, found {revision}")


def prepare_cipher(destination):
    package = destination / "Dependencies" / "SQLCipher.swift"
    framework = package / "SQLCipher.xcframework"
    if not framework.exists():
        downloads = ROOT / ".build" / "downloads"
        downloads.mkdir(parents=True, exist_ok=True)
        archive = downloads / f"SQLCipher-{CIPHER_VERSION}.xcframework.zip"
        if not archive.exists() or sha256(archive) != CIPHER_SHA256:
            with tempfile.TemporaryDirectory(dir=downloads) as temporary:
                download = Path(temporary) / archive.name
                url = f"https://github.com/sqlcipher/SQLCipher.swift/releases/download/{CIPHER_VERSION}/SQLCipher.xcframework.zip"
                run("curl", "--fail", "--location", "--silent", "--show-error",
                    "--retry", "2", "--connect-timeout", "20", "--max-time", "600",
                    "--output", str(download), url)
                if sha256(download) != CIPHER_SHA256:
                    raise ValueError("SQLCipher SwiftPM artifact checksum mismatch")
                download.replace(archive)
        package.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=package) as temporary:
            run("ditto", "-x", "-k", str(archive), temporary)
            (Path(temporary) / framework.name).rename(framework)

    package.joinpath("Package.swift").write_text('''// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SQLCipher",
    platforms: [.iOS(.v12)],
    products: [.library(name: "SQLCipher", targets: ["SQLCipher"])],
    targets: [.binaryTarget(name: "SQLCipher", path: "SQLCipher.xcframework")]
)
''')


def extract_design(destination):
    design = DESIGN.read_text()
    sql = re.findall(r"```sql\n(.*?)```", design, re.S)
    swift = re.findall(r"```swift\n(.*?)```", design, re.S)
    if not swift:
        raise ValueError("No Swift implementations found in the database design")

    def collect(prefix):
        return [block for block in sql if block.startswith(prefix)]

    def single(prefix):
        matches = collect(prefix)
        if len(matches) != 1:
            raise ValueError(f"Expected one SQL block starting with {prefix!r}")
        return matches[0]

    pages = collect("SELECT message_id, local_id, sort_bucket")
    if len(pages) != 2 or "(sort_bucket, sort_seq, local_id) <" not in pages[1]:
        raise ValueError("Could not identify both keyset pagination queries")
    files = single("CREATE TABLE media_file_index")
    main = [block for block in collect("CREATE TABLE ") if block != files]
    if not main:
        raise ValueError("No main database DDL found")
    fixtures = {
        "main": main, "search": [single("CREATE VIRTUAL TABLE fts_message")], "files": [files],
        "insert": single("INSERT INTO message ("),
        "lookup": single("SELECT local_id, message_id, conversation_id"),
        "confirm": single("UPDATE message\nSET client_msg_id"),
        "delete": single("UPDATE message\nSET is_deleted"),
        "page": pages[0], "nextPage": pages[1],
    }
    generated = destination / "Generated"
    generated.mkdir(exist_ok=True)
    (generated / "DatabaseDesign.swift").write_text("// Extracted from the database design by Tools/prepare.py.\n\n"
                                                    + "\n".join(swift))
    (generated / "SQL.json").write_text(json.dumps(fixtures, ensure_ascii=False, indent=2) + "\n")


def prepare(backend):
    destination = ROOT / ".build" / backend
    destination.mkdir(parents=True, exist_ok=True)
    for directory in ("Host", "Tests", "Fixtures"):
        target = destination / directory
        if target.exists():
            shutil.rmtree(target)
        shutil.copytree(ROOT / directory, target)
    project = "DatabaseDesignValidation.xcodeproj"
    shutil.copytree(ROOT / "Template" / project, destination / project, dirs_exist_ok=True)
    extract_design(destination)
    prepare_grdb(destination, backend)
    if backend == "cipher":
        prepare_cipher(destination)
    return destination


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("backend", choices=["plain", "cipher"])
    try:
        destination = prepare(parser.parse_args().backend)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"Preparation failed: {error}", file=sys.stderr)
        sys.exit(1)
    print(destination)
