Native iOS port of **Drunken Goddess Reflux** — unsigned IPA for TrollStore (iOS 16+, arm64).

**Bundle:** `com.pukey.drunkengoddessreflux` · **Version:** 1.0.2 · **Size:** 153 MiB
**SHA-256:** `0597d62cf187746f03f3899ca4713ab9c54e881a50d35b2635a67de229b67818`

## What's in it
- Title (original `WB_Title` tree + title movie + text tables/fonts; hover brush states)
- Difficulty select (`WB_DifficultySelect`, gauge Level 10/20, Straight/Strong cards)
- Intro event flow: door quote card → comic (EVE_000_000/010) → corridor → bar scene/choice → comic 080 → laughing CG → "I refuse." / "Okay." choice → full-bloom CG → StartMainGame
- First match board: Level 1 Round 1, hands overlay + obi plates, Change/Lock In, bottle pick, card tray, tutorial popup, result view (simplified rules)
- Original `WB_*.json` layouts, text tables (17), fonts (7), PNG assets (482) and sampled movie frames (108) from the shipped data

## Known non-1:1 (not the original 3D engine)
- Corridor / bar / glass scenes are sampled video frames or still stand-ins; no original 3D scene rendering exists in the shipped artifacts.
- Match board backdrop is a blurred still + drawn badge/icons; match rules are a simplified reconstruction (no full souls/cheers/discard/trick-stack rules).
- Missing original assets substituted: `T2DArray_Choise_*` hand textures (hands are cropped from `t_choise_wait_00.png`), `T_GLASS_A_TYPEA_LOOP_0001_Sprite`, `M_UI_BurnFireField`, `MI_Boot_Fam_ChromaKey`, `MP_MainGame_Runskill`/`DG_Pick` WB JSON.
- Title version shows "Ver.1.0.0" to match the reference video (text table says Ver.1.0.2).
