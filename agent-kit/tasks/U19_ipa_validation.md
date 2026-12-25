# Task U19 — IPA validation (Drunken Goddess native iPhone port v1.2)

- **Unit:** U19 (of 20; +5% of task4)
- **Role:** validation agent (phone/main agent is fine — read-only checks on the IPA)
- **Report file:** `U19_IPA_VALIDATION.md` (workspace root)
- **Input:** canonical IPA `/var/jb/tmp/dg/DrunkenGoddess.ipa` produced by U18.

First read `AGENTS.md`, `SESSION_CONTEXT.md`, `context/v12-unit-plan.md` row 19, and
`context/validate_ipa.sh`.

## Goal
Validate the delivered IPA thoroughly against the v1.2 requirements.

Run/check:
1. **Single IPA policy:** list `/var/jb/tmp/dg/` — exactly one IPA file
   (`DrunkenGoddess.ipa`), no duplicate/alias IPAs. Record size, sha256, mtime.
2. **Zip integrity:** `unzip -t` → no errors. Count entries; list first lines of `unzip -l`.
3. **Bundle identity:** in extracted/`Payload/DrunkenGoddess.app/Info.plist` (use `unzip -p`
   + `plutil`/python plistlib):
   - `CFBundleIdentifier` = `com.pukey.drunkengoddessreflux`
   - `CFBundleShortVersionString` = `1.0.2`
   - `CFBundleVersion` = 1 (or expected)
   - `MinimumOSVersion` = `16.0`
   - platform/UIDeviceFamily keys as expected (`iPhoneOS`, family 1/2).
4. **Architecture:** main binary `Payload/DrunkenGoddess.app/DrunkenGoddess` is arm64 Mach-O
   (device), not a simulator binary.
5. **Resources present/updated:** `Resources/` dirs in the app bundle: `wb`, `text`, `data`,
   `fonts`, `img`, `bar`, `frames` with expected files; check v1.2 evidence (`WB_Setting` rows,
   v1.2 text keys e.g. `SYS_VERSION_000` = Ver.1.0.2 / zh-Hant 1.2 lines, HardModifiers in code,
   MF_GameMenu WB files) where inspectable.
6. **Codesign:** ad-hoc code signature present (`codesign -dv` equivalent on Mac, or
   `ldid`/Mach-O inspection on phone) — report what tool verified what.
7. **Run provided validator:** `sh context/validate_ipa.sh /var/jb/tmp/dg/DrunkenGoddess.ipa`
   (read the script first to confirm its args/requirements; report PASS/FAIL lines).
8. Record all commands and raw results; disclose anything not checkable on phone.

## Acceptance check (unit U19)
- Validator PASS (or every FAIL explained with concrete evidence);
- sha256, size, entry count recorded;
- only one IPA in `/var/jb/tmp/dg/`.

## Deliverable: `U19_IPA_VALIDATION.md`
1. IPA path, size, sha256, entry count.
2. Table of checks with PASS/FAIL + evidence (commands/output).
3. Disclosures (checks not run/why).
