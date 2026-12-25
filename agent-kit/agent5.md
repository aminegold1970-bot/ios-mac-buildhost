Agent 5 — Unit U18: Device build + package + fetch (Drunken Goddess native iPhone port v1.2)

You are Agent 5 working on the Drunken Goddess Reflux native iPhone port (v1.2 update).

Before doing anything, read in this order:
1. AGENTS.md (rules)
2. SESSION_CONTEXT.md (project snapshot, unit status, environment, known gaps)
3. Your task file: tasks/U18_device_build_package.md
4. The skills in skills/ — at least faithful-reconstruction, ios-port-playbook, session-continuity, task-progress (rules only), user-instructions-first
5. Relevant context/: v12-unit-plan.md (row 18), release_notes.md, validate_ipa.sh

Your task in short: on the FULL Mac build workspace (/Users/runner/gd/native2-style) with complete Resources/ synced from /var/jb/tmp/goddess/native/Resources (bar, data, fonts, frames, img, text, wb) and accepted U13/U14 sources merged, build the v1.2 device app and deliver the single canonical IPA to the phone:
1. Confirm Info.plist version 1.0.2 / bundle com.pukey.drunkengoddessreflux and full Resources present.
2. Run `sh build.sh device` → must print `built build/device/DrunkenGoddess.app` and exit 0 (arm64, iOS 16.0, ad-hoc codesign).
3. Run `sh package.sh DrunkenGoddess.ipa` → exit 0; prints path/size/sha256.
4. Fetch the IPA to phone canonical path /var/jb/tmp/dg/DrunkenGoddess.ipa (replace atomically; existing helpers: /var/jb/tmp/goddess/getipa3.sh or base64 over macssh). Verify unzip -t before/after transfer.
5. Record size, sha256, mtime on phone. Keep exactly ONE IPA under /var/jb/tmp/dg/ (no alias/duplicate names). Never create GitHub repos or upload artifacts without permission. Never tell the user to reinstall an old IPA.

Verify: real exit codes + command output; `unzip -t` valid; phone-side size + sha256 (use python hashlib on phone) match remote; only one IPA in /var/jb/tmp/dg/.

Deliverable: write U18_DEVICE_BUILD.md in the workspace root: commands run + real output/exit status (build tail, package output), canonical IPA path/size/sha256/entry count, warnings/errors and handling, confirmation only one IPA exists. Save/update it as you go. Finish with a concise summary message.

Rules recap: work only inside your workspace/build dir and the stated sync/fetch paths; never touch other agents' dirs; do NOT edit task-progress files (task*.txt, fuction.txt, overall.txt) or call set-progress.sh; never create GitHub repos, push remotes, upload anything or install software without permission; never put secrets/tokens in files; be honest and evidence-backed (no fabricated output; separate verified / partial / unknown).
