# Goddess 3D intro visual fidelity — Evidence Ledger (2026-12-22)

Scope: first-person opening walk (CS_EVENT_000_00, Event000 lighting) and bar dialogue (CS_EVENT_000_01, MainGame lighting).
Board / match / menus / comics are untouched in this pass.

## VERIFIED (evidence)
- Geometry: 310 actors, 316 EV drawables / 301 MG drawables, 0 mesh failures, 144 materials, 129 base textures, 71 normals, 13 ORM maps. Raycast + albedo renders confirm bricks, checker floor, arched back-bar shelf, fences, bottles, pictures, counter, door, stools in scene.
- Lights: EV 15 lights, MG 3 lights loaded from bar_layout.json (tags Light_Event000 / Light_MainGame).
- Camera rig: ref C++ (reflux-player/.../DGScript.cpp:540-560) = UE rig Far (0,40,170) yaw -90 FOV 70 + SetCameraOffset(100,-55,25) -> MG bar eye glTF (-0.55,1.95,-0.60) fovX 69 looking -Z; Fam home glTF (0,1.70,-2.0) right of centre. Framing vs reference dialogue frames r_056/r_062 confirmed. First-person walk uses FOV 90 (UE first-person default), spawn UE (539.6,17.7) yaw -160.
- Bottle cards: MIS_T_*/MI_T_* textures decoded (T_SideBottle_Front01 etc, 512x512 rows of illustrated purple/pink bottles on opaque black bg). Rendered as opaque two-sided unlit HDR-tinted quads (flags 4|16): painted black gaps stay dark, rows read as purple/magenta bottles in front of the pale backlight panels. Verified b_final/r_056/r_062 and walk ev_fin_mid.
- Backlight panels: /Engine/BasicShapes/Plane basic primitive fixed from UE local XY to glTF XZ basis (normal +Y); bottlelight_Inst planes at UE (-139.7/-404.4/143.9), (150.4,-404.4,143.9), (6.7,-429.2,143.9) scale (0.86,3.49,1)/(1.75,3.92,1) rot roll 90 now stand vertical behind the shelves like reference backlights.
- Bottlelight_Inst tint from DGMatch.cpp WallGlow vector param (68.330666, 16.63703, 43.608406) a=.46087, x wallBoost 0.3 (MG), plus MG-only desaturation toward pale pink-white (backPaleMG 0.55) matching r_056/r_062 pale panels. Verified b_final vs r_062: pale pink-white backlit panels, purple bottle rows, dark wood arches, left brick wall edge, strong vignette, Fam fills right ~50%.
- DOF: half-res separable gaussian on 3D scene only; Fam composited crisp after post. Enabled in MG bar (spread [1.2,1.8] half-res texels scaled to height), disabled for first-person walk (reference walk frames are sharp). Verified b_final vs r_062 and ev_fin_sp.
- Fam billboard: green-screen keyed video frames, depth-tested overlay (lessEqual, no write) against sceneDepth resolved from MSAA depth; hidden behind walls at spawn/foreground, visible through bar opening. MG tint dimmed (famDimMG 0.84, warm 0.97/0.985) + vignette to sit in the dim bar ambient like r_062; EV walk keeps full brightness.
- EV walk lighting (CS_EVENT_000_00): Event000 exposure = exposureBase(0.036828) x eventExposureScale 1.8; eventLightScale 0.35 with legacy (non-inverse-square) falloff for EV fill lights (SpotLight_25 pool stays inverse-square); coneBoost 5.0; EV glow scale 0.55; EV bottle-card scale 0.7; evBottleBoost 20. Verified vs wk_47.0b/48.2/49.4: dark corridor with visible left brick wall (mortar lines, red pictures), red door, warm pointed cone shaft on central brick, checker floor with bright white-pink pool under red stool, bar counter with purple bottle racks/lanterns/Fam pink glow, ceiling lamps, upper right brick pillar. Walk near bar (WALKPOS 300/180) reads rich bottle shelves, lanterns, counter, checker floor, crisp Fam.
- Depth-tested overlay verified for Fam/wave/glass passes.
- Subtitle: StoryText leftAlign; MG bar frame (605, 35, 1100, 130) left-aligned, fontSize 32; typing "I'm Femme Soule. / The demon of drink, fated to be bound to you, Darling." begins at upper-left x≈410 design-scale, matching r_056/r_062 placement. Dialogue auto-advances to subsequent lines ("Hehe. This is a bar...").
- Transition: walk reaching bar end triggers fade -> CS_EVENT_000_01 MG bar scene (verified ev_trans: MG look + line 0 typing).
- Unlit path and cone multiply by scene exposure (F.cameraPos.w) like UE.

## PARTIAL / IN PROGRESS
- EV walk ambient balance: lower half of the right brick pillar and the table/ring highlight on the right remain very dark / bright-striped respectively versus reference wk_47.0b; corridor checker foreground tiles read brighter/whiter than reference's dim purple-grey. Overall composition, objects and mood are readable and close.
- Walk guide ("WASD Move" bar) and walk subtitle ("This way.") use earlier layout approximations (guide bottom-centre; original top-centre subtitle / WB brush).
- MG centre backlight panels now pale pink-white but slightly more uniform than reference's striped fabric/pleated look; grey shelf fence bars act as mullions under DOF.

## KNOWN DEVIATIONS (non-1:1, carried forward)
- Custom Metal bar renderer vs UE5 original; simple PBR + hemi ambient + fog approximation, no Lumen/GI, no real area lights, no true DOF bokeh; EV fill lights use legacy falloff to match mood (not UE inverse-square).
- Bottle cards are opaque unlit quads driven by static HDR tint (original uses opaque painted textures + dynamic light); per-actor/dynamic bottle lighting (WallGlow MID K) not reproduced per-frame.
- Missing original packages/assets: T2DArray_Choise hands, M_UI_BurnFireField, MI_Boot_Fam_ChromaKey, WB JSONs (MP_MainGame_Runskill/DG_Pick), T_Num_10 marker; bar material params JSON absent (using orig mat dump + fallbacks).
- Fam/wave/glass are 2D billboards rather than original ADGSprite/BP playback details.

## UNKNOWN
- Exact original UE post-process defaults for MainGame volume keys not overridden in layout; approximated (ppMain identity, bloom .2, vignette .4).
- Exact intended UE exposure units for Event000 first-person walk (our exposure x1.8 + legacy fill falloff is an empirical match to reference frames, not derived from UE EV math).
- Exact intended role of bottlelight_Inst wall panels / MI_BottleLight_Event000 alpha (two-sided unlit plane; additive for EV variant).
