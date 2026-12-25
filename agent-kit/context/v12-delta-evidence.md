# v1.2 update evidence ledger (unit 1 prep)

- Original on phone `/var/jb/var/mobile/original/`: 1.2 (PUKEY_GODDESS_SHOT_TRICK.exe sha256 dfbaba080d024d80800c…).
- Mac RAR `PUKEY_GODDESS_SHOT_TRICK v1.0.2` extraction `/Users/runner/gd/upd/game/game`: same exe sha256 dfbaba080d024d80800c…; paks hashes == phone paks (`phone_paks_sha.txt`):
  - PUKEY_GODDESS_SHOT_TRICK-Windows.utoc 6a4290fe24af158d…
  - global.utoc df13f8e852adcf1d…
  - PUKEY_GODDESS_SHOT_TRICK-Windows.pak 5ce71aed856d5d41…
- Extracted `data12.sha256` (406 files) vs old `pack_data_102.sha256`: 0 changed / 0 missing / 0 extra.
- Port Resources vs 1.2 pack_data: Text 17/17 sha256 identical, UI 99/99 identical, Game 261/261 identical (AuraPoints/FamAnim/FamMouth/Scripts/Seq identical).
- Text already contains 1.2 zh-Hant lines (接關繼續, 豐饒女神, 不行了 in UI/Battle/BarTalk).
- `reflux-player` at 352f361 "Version 0.2.6" (game 1.0.2).
- Delta to implement:
  1. 1.0.1 Settings: Special Effects toggle (default ON), Exploration FOV 70–110 default 80, Movement Speed 50–130% step 10 default 100, Look Sensitivity default 3 (was 5), plus existing volume rows.
  2. 1.0.1 pause menu / MENU button usable during Drunken Deception; View Hand button during Femme's Deception proposals.
  3. 1.0.2 HardModifiers Strong: Astaquila ignores 50% max-intoxication requirement; Demon's Decree+Astaquila weight 1→2; Femme's Blessing+Astaquila weight 1→2; zh-Hant text (already in data); Win11 Smart App Control (N/A iOS).
  4. Native MatchUI.swift is a 17-line stub; real WB-based match flow must be implemented.
