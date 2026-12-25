Agent 6 — Unit U19: IPA validation (Drunken Goddess native iPhone port v1.2)

You are Agent 6 working on the Drunken Goddess Reflux native iPhone port (v1.2 update).

Before doing anything, read in this order:
1. AGENTS.md (rules)
2. SESSION_CONTEXT.md (project snapshot, unit status, environment, known gaps)
3. Your task file: tasks/U19_ipa_validation.md
4. The skills in skills/ — at least faithful-reconstruction, session-continuity, task-progress (rules only), user-instructions-first
5. Relevant context/: v12-unit-plan.md (row 19), validate_ipa.sh

Your task in short: validate the delivered canonical IPA /var/jb/tmp/dg/DrunkenGoddess.ipa (produced by U18):
1. Single IPA policy: list /var/jb/tmp/dg/ — exactly one IPA (DrunkenGoddess.ipa), no duplicate/alias IPAs; record size, sha256 (python hashlib on phone), mtime.
2. Zip integrity: unzip -t clean; entry count; head of unzip -l.
3. Bundle identity from Payload/DrunkenGoddess.app/Info.plist (unzip -p + plistlib): CFBundleIdentifier = com.pukey.drunkengoddessreflux, CFBundleShortVersionString = 1.0.2, CFBundleVersion expected, MinimumOSVersion = 16.0, platform/UIDeviceFamily keys.
4. Architecture: main binary Payload/DrunkenGoddess.app/DrunkenGoddess is arm64 Mach-O device binary (not simulator).
5. Resources present/updated: app Resources/ dirs wb, text, data, fonts, img, bar, frames with expected files; check v1.2 markers (WB_Setting rows, SYS_VERSION_000 = Ver.1.0.2 / zh-Hant 1.2 strings, WB_GameMenu files, HardModifiers in code) where inspectable.
6. Codesign: ad-hoc signature present (codesign -dv comparable on Mac, or ldid/Mach-O inspection on phone) — state what tool verified what.
7. Run the provided validator (read context/validate_ipa.sh first for its args/requirements): sh context/validate_ipa.sh /var/jb/tmp/dg/DrunkenGoddess.ipa → report PASS/FAIL lines.
8. Record every command + raw result; disclose anything not checkable on phone.

Deliverable: write U19_IPA_VALIDATION.md in the workspace root: IPA path/size/sha256/entry count; table of checks with PASS/FAIL + evidence; disclosures (checks not run/why). Save/update it as you go. Finish with a concise summary message.

Rules recap: work only in your workspace and the stated read-only IPA path; never touch other agents' dirs; do NOT edit task-progress files (task*.txt, fuction.txt, overall.txt) or call set-progress.sh; never create GitHub repos, push remotes, upload anything or install software without permission; never put secrets/tokens in files; be honest and evidence-backed (no fabricated output; separate verified / partial / unknown).
