"""Verify the package release before any job receives publishing permissions."""

import argparse
import re
import sys
from pathlib import Path

args = argparse.ArgumentParser()
args.add_argument("--tag", help="Version to publish, without a v prefix")
args.add_argument("--tracked", action="store_true", help="Check NUL-separated repository files on stdin")
options = args.parse_args()


def check(valid, message):
    if not valid:
        sys.exit(message)


def read(path):
    return Path(path).read_text(encoding="utf-8")


number = r"(?:0|[1-9][0-9]*)"
semver = re.compile(rf"{number}\.{number}\.{number}")
sections = re.split(r"^## (.+)$", read("CHANGELOG.md"), flags=re.M)
versions = sections[1::2]
check(versions and all(map(semver.fullmatch, versions)), "Use numeric major.minor.patch changelog headings.")
ordered = [tuple(map(int, v.split("."))) for v in versions]
check(ordered == sorted(set(ordered), reverse=True), "Changelog releases must be unique and newest first.")
check(all(re.search(r"^- \S", body, re.M) for body in sections[2::2]), "Add release notes for each version.")
version = versions[0]
if options.tag is not None:
    check(options.tag == version, "Tag does not match the latest release.")
check("SuperMacaw SDK License" in read("LICENSE"), "Include the customer license.")
readme = read("README.md")
check("## What is SuperMacaw?" in readme, "Explain the product in README.md.")
check(f"Beta {version}" in readme.splitlines()[0], "Update the README version.")
check(version in read("llms.txt"), "Update the coding agent instructions.")
check(f'exact: "{version}"' in readme, "Update the SwiftPM installation example.")
check('.library(name: "SuperMacaw"' in read("Package.swift"), "Unexpected Swift package product.")

# Only inspect tracked data in CI. Local build caches and user settings stay private.
if options.tracked:
    paths = sys.stdin.buffer.read().split(b"\0")
    check(len(paths) > 1, "No tracked files supplied.")
    sensitive = re.compile(
        rb"-----BEGIN [A-Z ]*PRIVATE KEY-----|(?:gh[pousr]_|github_pat_|sk_live_|whsec_)[\w-]{16,}"
        rb"|(?:mongodb(?:\+srv)?|postgres(?:ql)?)://[^\s]+@|(?<![a-fA-F0-9])[a-fA-F0-9]{64}(?![a-fA-F0-9])"
    )
    for raw in paths:
        if not raw:
            continue
        file = Path(raw.decode("utf-8"))
        check(file.is_file() and not file.is_symlink(), "Release files must be regular files.")
        check(not file.name.startswith(".env") and file.suffix.lower() not in {
            ".pem", ".p8", ".p12", ".jks", ".key", ".keystore", ".mobileprovision"
        } and file.name not in {"credentials.json", "local.properties", ".npmrc", ".netrc"},
              "Remove private configuration files.")
        data = file.read_bytes()
        check(b"\0" not in data and not sensitive.search(data),
              "Review tracked files for binary content or credential-like values.")
print("Validated SuperMacaw release", version)
