# Task U18 — Device build + package + fetch (Drunken Goddess native iPhone port v1.2)

- **Unit:** U18 (of 20; +5% of task4)
- **Role:** build agent (full Mac build host)
- **Report file:** `U18_DEVICE_BUILD.md` (workspace root)
- **Workspace:** FULL build workspace (`/Users/runner/gd/native2`-style) with complete `Resources/`
  synced from `/var/jb/tmp/goddess/native/Resources` (bar, data, fonts, frames, img, text, wb).

First read `AGENTS.md`, `SESSION_CONTEXT.md`, `context/v12-unit-plan.md` row 18,
`context/release_notes.md`, and `context/validate_ipa.sh`.

## Goal
Build the v1.2 device app, package the unsigned IPA, and fetch it to the single canonical phone
path.

Steps:
1. Confirm sources in the full workspace are the accepted merged version (U13/U14 included) and
   full `Resources/` is present (`Info.plist` says version 1.0.2, bundle
   `com.pukey.drunkengoddessreflux`).
2. Device build on Mac:
   `sh build.sh device` → must print `built build/device/DrunkenGoddess.app` and exit 0
   (arm64, iOS 16.0 target, ad-hoc codesign).
3. Package:
   `sh package.sh DrunkenGoddess.ipa` → prints path/size/sha256 and zip head; exit 0.
4. Fetch to phone canonical path using the existing transfer method (base64 over macssh or
   `/var/jb/tmp/goddess/getipa2.sh` / `getipa3.sh` pattern) into
   `/var/jb/tmp/dg/DrunkenGoddess.ipa` (replace atomically; keep exactly ONE IPA there).
5. Record on the phone: size, sha256, mtime; verify `unzip -t` on the Mac IPA before/after
   transfer.

Constraints:
- Deliver exactly ONE canonical IPA `/var/jb/tmp/dg/DrunkenGoddess.ipa`; no alias/duplicate
  names. Do not create GitHub repos or upload artifacts anywhere without the user's permission.
- Never ask the user to reinstall an old IPA; this is the new build for the next install.

## Acceptance check (unit U18)
- Mac device build rc=0;
- Mac package rc=0;
- Canonical IPA fetched to `/var/jb/tmp/dg/DrunkenGoddess.ipa` with size + sha256 recorded;
- Only one IPA under `/var/jb/tmp/dg/`.

## Deliverable: `U18_DEVICE_BUILD.md`
1. Commands run + real exit status/output (build tail, package output).
2. Canonical IPA path, size, sha256, file count/entries from `unzip -l`.
3. Any warnings/errors (e.g., codesign notes) and how handled.
4. Confirmation only one IPA exists in `/var/jb/tmp/dg/`.

## Current state note
Last canonical IPA before this step: 391,465,321 bytes, sha256
`87d5b5ff1f2add2ad7513109bf8f31766e0920c0bf9eee31b029e2b40ab9a399` (2026-12-24 13:45 UTC).
Build host must be dispatched (`host3.yml`) before running. Save the report incrementally.
