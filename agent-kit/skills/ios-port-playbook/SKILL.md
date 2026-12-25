---
name: ios-port-playbook
description: Use when porting a PC/console/mobile game to unsigned iOS (TrollStore IPA), updating an existing port to a new game version, reverse-engineering engines (Unity, Cocos2d-x, Electron/Phaser, Wine/FEX), or fixing iOS version compatibility and CI build pipelines. Hard-won recipes and gotchas from MDRG (Unity native), ApostateVerity, Madeira (Wine/FEX/DXMT fork), SEKSCAPE (Electron/Phaser WKWebView), and Yu-Gi-Oh! DG64 (Cocos2d-x native rebuild).
---

# iOS game port playbook

Battle-tested lessons from every port/project so far. Project details live in
`~/.local/share/opencode/files/memory/projects/<name>/`; read those first.

## 1. Non-negotiable expectations

- **Authentic content/UI, never placeholders.** User checks against the original
  game. For Unity, use a real native Unity build (not a WebGL/WKWebView
  wrapper) when the original is native. For Cocos2d-x, rebuild layouts from the
  original binary (Ghidra/REA) and assets, not invented UIKit screens.
- **One canonical unsigned IPA** per app (no alias copies, no zip with dSYMs).
  Validate before delivering and delete intermediates/staging dirs.
- **No GitHub repo/release/upload without approval.** Routine pushes/builds to
  the existing project's repo are fine. Never create a brand-new repo for a
  port unless the user asked (Sekscape lesson: empty repo deleted on objection).
- **Heavy work never runs on the phone.** Use GitHub Actions macOS runners or a
  Mac host. Phone only does small greps, edits, API calls, streaming scans.
- **Stay under `/var/jb`**, delete temp files, never store tokens/passwords in
  memory. Disk is tight (~4 GB free); avoid downloading >1 GB artifacts until
  needed and remove old ones.
- **Keep `task.txt` and `overall.txt` current** via `set-progress.sh` (default
  +5% per unit, real % — record every unit, `done` refuses >1-step jump to 100%, `PROGRESS_STEP=2` for fine-grained work; overall.txt holds overall
  port %) and update project memory at milestones. Don't mention percentages to
  the user.

## 2. Pick the strategy by engine

| Engine / bundle | Best path | Notes |
|---|---|---|
| Unity Mono (`Managed/GameAssembly.dll`) | AssetRipper full-project export → native Unity iOS build | Easiest; decompile C# with ILSpy, preserve GUIDs |
| Unity IL2CPP | AssetRipper export + Il2CppDumper/Cpp2IL | Assets easy, code harder; same build pipeline |
| Electron + HTML5 (Phaser/WebGL) | WKWebView wrapper + bundled web app, local loopback HTTP server | Only when game is already web tech; optimize assets if huge |
| Cocos2d-x C++ armv7 | Native arm64 rebuild in Swift/ObjC + C++ core; reverse scene classes from binary | Original armv7 won't run on arm64; authenticity must come from RE |
| Wine/FEX/DXMT on iOS | Fork of existing iOS Wine loader; merge upstream, port Swift/deps to target iOS | See Madeira section; Jetsam/GPU faults are the usual runtime walls |

## 3. Unity native port recipe (MDRG / ApostateVerity)

Pipeline on GitHub Actions (`ios.yml`, `workflow_dispatch` only):

1. **Export** pinned original macOS Mono build via `fetch_mac_build.py` +
   AssetRipper-CLI (`export.yml`) → artifact `mdrg-unity-export`. Patch
   `ReferenceAssemblies.cs` so `"GameAssembly"` is predefined (gives `.cs.meta`
   GUIDs with decompiled C#).
2. **Prepare** (`scripts/prepare_project.py`, deterministic + re-runnable):
   - extract `ExportedProject/`
   - drop conflicting plugins (`UniTask.dll`, `UnityEngine.*Module.dll`) and
     duplicate `AssemblyInfo.cs`
   - set `Editor: enabled: 1` on all plugin `.dll.meta` (AssetRipper exports
     player-only)
   - patch ILSpy artifacts: namespace ambiguity aliases (`System.Numerics` vs
     UnityEngine vector/quaternion types, `Debug`, `NotNull`), qualified enums
     (`CompressionLevel`), local-function/lambda capture restrictions (move
     into lambda), shadowed variables/named tuple elements, ZString builder →
     plain string. Insert aliases **after** usings so attributes stay attached.
   - overlay native libs extracted from `.unitypackage` (e.g. Live2D Cubism
     `libLive2DCubismCore.a` + meta GUID), restored UniTask source, editor build
     scripts (`iOSBuild.cs`, `ContentProbe.cs`); verify zero GUID collisions.
   - keep exported `Packages/manifest.json` and plugin DLLs so scene/prefab YAML
     GUID/fileID references still resolve.
3. **Compile-only mode first** (`mode=compile`) is much faster than full build;
   logs saved as diagnostics artifact (`unity-import.log`, `prepare.log`).
   Watch idle logs, kill hung Unity imports (iconservicesagent hang on Xcode
   16.4 / macos-26-intel workaround).
4. **Build mode**: Unity batch `iOSBuild.Build` (IL2CPP) → patch Info.plist →
   `xcodebuild archive CODE_SIGNING_ALLOWED=NO` → `Payload/` → unsigned IPA →
   artifact + prerelease `ios-build-<run_number>` with direct IPA asset.
5. **License**: `Unity.Licensing.Client --activate-all` with repo secrets
   `UNITY_EMAIL`/`UNITY_PASSWORD` (or `UNITY_LICENSE` .ulf), return seat in
   `if: always()`.
6. **Release** as GitHub prerelease with only `MDRG-unsigned.ipa`; user installs
   with TrollStore.

### Content recovery (Addressables / Localization / Audio)

- AssetRipper's exported Localization `.asset` files are ~400 B empty
  placeholders, and `Addressables`/`LocalizationSettings` assets may be absent.
  Real data lives in `StreamingAssets/aa/StandaloneOSX/*.bundle`.
- Decode bundles without Unity: parse SerializedFile/MonoBehaviour raw (see
  `unityparse.py` / `extract_localization.py` in MDRG work) or UnityPy; classify
  StringTable/AssetTable/Locale/SharedTableData from catalog.
- Reconstruct into custom Resources (MDRG v2 manifest `MDRG` magic + table
  `MDT1` files under `Resources/mdrg_localization`, 30 locales / 14 shared
  tables / 360 table files) and bootstrap Unity Localization at runtime.
- iOS cannot use StandaloneOSX Addressables bundles: rewire audio to exported
  `.ogg` files in `Resources/mdrg_music/<ClipReferenceGuid>.ogg` +
  `Resources.Load` (87 songs wired), repair zero-size WAVs, rename mismatched
  `_R` references (`_R`→`_R`).
- Runtime self-test logs matter: log selected locale, its 5 font resolutions
  (font/material/shader/atlas), and color rule to device log.

### Localization text/font/color parity audit

- `LocaleFontMetadata` has 5 `SerializableAutomaticReference<TMP_FontAsset>`
  (Main, Commissioner, Noto, Fontarto, Monospace). `GetFont` resolves locale's
  own metadata then `locale.GetFallbacks()` chain.
- `LocalizeTextMeshProFont.ApplyLocale` sets `textMeshProUGUI.font`, `material =
  font.material`, and for **Fontarto** forces `Color.black` for `ja`, `zh-Hans`,
  `ko`, `th`, `zh-Hant`, else `Color.white`.
- Verify all TMP fonts have shader/material/atlas (MDRG: 17 TMP fonts, 96 files,
  573 components, `_fontType` modes 0..4). Check all 30 locales resolve all 5
  fonts, 360 tables / entry counts match original.
- **Diff original versions directly** (parse original bundles with UnityPy,
  compare table keys) to prove new game version content is real and extraction
  is complete (0.97.12→0.98.2: shared UI keys 1489→1527 +38, 0 removed; UI_en
  +38; Story +319; Items +145; etc.).

### Updating a port to a new game version

1. Pin the new source: URL/id, zip size, sha256, original `Info.plist` version,
   Unity version + changeset, `GameAssembly.dll` size.
2. Update workflow defaults (`version`, `export_run_id`, Unity version), fetch
   scripts, validator expected version, README.
3. Run export → inspect artifact stats (file count, bytes, project version,
   asset count) → update prepare patches for new decompile compile errors.
4. Bump build number / release tag naturally from run number.
5. Keep previous version artifact/release intact for fallback.

## 4. Cocos2d-x native rebuild (Yu-Gi-Oh! DG64)

- Original iOS binary was **armv7** (can't run on arm64/simulator). Static
  inspection alone is not a port. Use **Ghidra/REA** on the original executable
  to recover scene `init` methods, design resolution (2048×1536), Cocos y-up
  coordinates, anchor points, scales, 9-slice caps, additive blends, animation
  timings, font names/sizes/colors, localized plist strings.
- **Pick the newest/fullest data source**: Android 121a OBB (11,274 files,
  574 MB) was newer than iOS 0.514 bundle (8,828 files) and had
  `MainMenuSceneLoc_en.plist`, `gs_icon_setting.png`, 7,710 JPG card art, 799
  `.ydc`, 20 fonts. Verify content tree hash when comparing sets; delete
  duplicates and keep one canonical resource dir.
- Build arm64 on Mac: `clang++ -target arm64-apple-ios16.0 -isysroot iphoneos
  -O2 -std=c++17` for C++ core + `swiftc -target arm64-apple-ios16.0 -sdk
  iphoneos -import-objc-header src/ocgbridge.h ...` link static libs; on phone
  `ldid -S` sign, rezip with Python `zipfile` preserving Unix modes (binary
  0755). Validate arch/minos (`otool -l`), CRC, Info.plist, resources.
- Simulator QA: build arm64-simulator variant, launch with test args
  (`-startMainMenu`), rotate screenshot 270° if needed, fix missing assets.
- Don't present placeholder UIKit stand-ins as original UI; deliver only what
  is authentic and say what remains.

## 5. Electron/HTML5 wrapper (SEKSCAPE)

- Extract Electron asar/NSIS 7z; game is web tech (Phaser 3 + Spine 4.2.17) →
  WKWebView wrapper is legitimate.
- Swift UIKit app: landscape only, fullscreen, hidden status bar/home indicator,
  idle timer disabled, `AVAudioSession .playback`, WKWebView autoplay
  `mediaTypesRequiringUserActionForPlayback=[]`, `allowsInlineMediaPlayback`,
  no scroll/bounce, `window.open` → Safari shim, touch CSS fixes.
- Serve bundle via local POSIX loopback HTTP server on a **fixed port** (52731)
  so `localStorage` origin stays stable; support Range + MIME; ATS allow local.
- Keep game fully offline: bundle fonts/audio/assets; JS patches via esbuild;
  source maps expose original `src/*.js`.
- **Asset downscale safe recipe** (see
  `files/docs/spine-live2d-safe-asset-downscale.md` + `files/scripts/sekscape/`):
  - Spine atlases: crop region → downscale in **premultiplied raw-band space**
    (split R/G/B/A as L, Lanczos, clamp RGB≤A), 1px extrude, repack pages, scale
    every `.atlas` coordinate field (`bounds`, `offsets`, `orig`, `size`,
    `offset`, `xy`) and page `size`; never resize PMA RGBA directly.
  - Live2D Cubism: UVs normalized to whole page → resize each texture page
    uniformly, never crop/repack; don't touch `.moc3`.
  - Standalone straight-alpha PNGs: premultiply → Lanczos → clamp →
    un-premultiply; record original size in `logical-sizes.js` and patch
    Phaser `ImageFile`/`TextureSource` to lay out at logical size while GPU uses
    physical size.
  - Validate: PMA invariant, transparent RGB=0, atlas region crops, manifest
    mismatches = 0, headless browser touch tests, iOS simulator render.
- Polish after install: fix unreadable font mappings, force user's language if
  requested, add on-screen touch controls for keyboard-only minigames using
  game's own input handlers; avoid over-testing when user says they'll test.

## 6. Wine/FEX/DXMT iOS fork (Madeira)

- **Fork hygiene**: merge upstream cleanly, then restore fork-only files
  explicitly; `git diff --name-status <upstream> HEAD` must show zero deletions
  of upstream features. Understand what upstream dropped (0.2.216 removed old
  two-look/zoom-grid UI); restore fork features (GlassSkin, LiquidMetal,
  LibraryStatus, TrollStore JIT, Performance mode) via compat file, don't
  resurrect obsolete upstream code. Guard upstream-only new APIs rather than
  deleting code.
- **iOS 16.4 + Xcode 26 SDK Swift compatibility**:
  - `.foregroundStyle(AnyShapeStyle)` → keep `.foregroundStyle(value)`, do NOT
    pass dynamic `AnyShapeStyle` to `.foregroundColor`; `.foregroundColor(.tertiary)`
    → `.foregroundStyle(.tertiary)`.
  - Two-arg `.onChange(of:) { _, _ in }` → one-arg `{ _ in }` for iOS 16.
  - Replace iOS 17+/18+ SwiftUI APIs with `Compatibility.swift` helpers
    (`#available` preserves original path on iOS 17+): `ContentUnavailableView`,
    `contentMargins`, `onGeometryChange`, `navigationDestination(item:)`,
    `sensoryFeedback`, `contentTransition(.symbolEffect)`, `defaultScrollAnchor`,
    `colorEffect`, etc.
  - Wrap `if #available / else` in `Group { }` before chaining modifiers
    (`.padding` on if/else fails).
  - `@available(iOS 17.5, *)` for Pencil squeeze delegate; gate iOS 27-only
    `UISceneAccessory.registerSceneAccessory` behind `#if IOS27_SDK` and have
    `package-ipa.sh` add `OTHER_SWIFT_FLAGS=-DIOS27_SDK` only when SDK major ≥27.
  - Deployment target: 16.4 current; 16.0 is realistic floor (NavigationStack,
    Grid, ViewThatFits, ShareLink, presentationDetents, scrollContentBackground
    are iOS 16.0); below 16 needs major backport. Keep StikJIT helper target 26.
  - Version identity: fork releases use own `MARKETING_VERSION 0.2.1` +
    `CURRENT_PROJECT_VERSION 18` (not upstream 0.2.201/201).
- **CI on Intel**:
  - All jobs `macos-26-intel` (avoids xcode-27 arm64 host differences); warm
    arm64 caches reusable via `MADEIRA_CACHE_SDK/RUST/GRAPHICS` overrides.
  - `tools/build/build-runtime-component.sh` is hashed into cache keys — do NOT
    edit lightly; `check-build-inputs.py` asserts exact workflow counts/keys.
    Run host checks before push: `check-build-inputs.py`,
    `check-ci-component-keys.py`, `check-ci-llvm-cache.py`,
    `check-dxmt-metal-api-compat.py`, `check-clean-bootstrap.py`,
    `check-app-link-inputs.py` (some need macOS/plutil, skip local-only fails).
  - Homebrew Intel on macOS 26 has no bottles for some tools → `ci-host-env.bash`
    (venv meson, bison bottle, llvm@22, 7zz) + `brew` shim that only installs
    missing formulas.
  - Bound parallelism `JOBS=2` / `CMAKE_BUILD_PARALLEL_LEVEL=2` so 8 GB runners
    don't lose communication during Wine/FEX builds.
  - Cache markers: skip Wine/FreeType rebuild when restored cache markers exist
    (restored mtimes look newer); cache keys cover recipes.
  - Intel Wine configure defaults `enable_*` to host arch; for aarch64-only tree
    add explicit `--enable-conhost=aarch64 --enable-plugplay=aarch64
    --enable-rpcss=aarch64 --enable-services=aarch64 --enable-spoolsv=aarch64
    --enable-termsv=aarch64 --enable-wineboot=aarch64
    --enable-winemenubuilder=aarch64 --enable-wuauserv=aarch64`.
- **DXMT/Wine patch stack**: numbered patches in `build/dxmt-patches/` and
  `build/wine-patches/`, verify apply + reverse-apply on submodule pin, update
  README compat table; patches hash into dxmt-ios cache key (expect rebuild).
  - Half-res single-mip BC textures when `d3d11.mipClampBC>0`: A13 has no BC
    decode; 2048² BC3 = 4 MB RGBA8 → 63 textures ≈ 1 GB, triggers Jetsam
    (~2.1 GB per-process limit). Half-res (2×2 box) cuts ~1 GB → 252 MB.
  - Unbound D3D11 SRVs: encode dummy resources per (kind, component class) and
    zeroed cbuffer/TextureBuffer dummies; fixes frame-0 GPU page fault at addr
    64 (`kIOGPUCommandBufferCallbackErrorPageFault`). Add `[srv-dummy]` log.
  - Per-game config `<container>/Library/Application Support/GameConfigs/<fnv>.cfg`
    holds `dxmt = d3d11.mipClampBC=1`; **reinstall wipes container**, re-add
    after fresh install. Tiny per-game config not game profile.
- **Device debugging**: read `/var/jb/var/mobile/log/` (`madeira-log.txt`,
  `JetsamEvent-*.ips`, `gpuEvent-*.ips`). Distinguish Jetsam (footprint/rpages)
  from GPU command-buffer faults from guest SEGV. Confirm build fixes via
  symbols/strings in IPA and runtime log markers (`[game-cfg]`, `[mip-clamp]`,
  `[bc-decode]`, `[srv-dummy]`, `[jit-trollstore]`, `[performance-mode]`).
  Don't assume a config edit persists across reinstall.
- **TrollStore JIT**: `mmap(MAP_JIT)` may fail EINVAL; use named no-footprint
  dual-map entry (`com.apple.private.memory.ownership_transfer`), pools, JIT
  coordinator priority TrollStore → StikDebug → built-in. Built-in StikJIT
  helper stays iOS 26+.
- Build output: artifact `Madeira-ipa`, `validate_madeira.py <ipa> <build>` checks
  zip CRC/entries, Info.plist version/build/min iOS, entitlements
  (`get-task-allow`, `allow-jit`, `increased-memory-limit`,
  `extended-virtual-addressing`, `com.apple.private.memory.ownership_transfer`),
  markers/symbols, runtime component dirs.

## 7. CI runner patterns

- Pin macOS runner image explicitly (`macos-26-intel` for Unity/Wine).
- Cache big things (Unity editor, Unity Library, runtime components); key on
  export run id / recipe hash / submodule SHA; keep cache inventory <10 GB.
- Add heartbeat/progress logs so runs don't look stuck (user checks often).
- Download artifacts + logs via `gh api .../actions/runs/<id>/artifacts`;
  `gh run view --log` unavailable while running; job log API
  `gh api repos/<owner>/<repo>/actions/jobs/<job>/logs`; diagnostics artifact
  for failed step logs. Retry flaky `gh` calls.
- Background watcher scripts log status every ~20s; don't poll manually.
- Git push from phone where git credential helper fails:
  `AUTH=$(python3 -c "import base64,subprocess;t=subprocess.check_output(['gh','auth','token']).decode().strip();print(base64.b64encode(('x-access-token:'+t).encode()).decode())") && git -c credential.helper= -c http.extraHeader="Authorization: basic $AUTH" push origin HEAD:main`
  (or GIT_ASKPASS wrapper); never print/store token.
- Workflow edits can break input-key check tests; run local unit tests first.

## 8. IPA packaging & validation checklist

1. Download artifact / release asset to fresh temp dir; compare byte size.
2. `zipfile.testzip()` is None; read `Payload/*.app/Info.plist` (version, build,
   bundle ID, `MinimumOSVersion`, orientations, `CFBundleExecutable`).
3. Mach-O: arch arm64, platform iOS, minos, executable bit in zip; `ldid -e`
   entitlements if signed; check embedded markers/fix symbols.
4. Verify content: manifest/table files, locales, fonts, audio, resources count;
   for wrappers check `www` files and game.js size; for native check core libs.
5. Move **one** canonical IPA to `/var/jb/tmp/<project>/<Name>.ipa`, remove
   staging/duplicate dirs; report size + sha256 + what was fixed.
6. For GitHub releases: prerelease tag `ios-build-<run>`, direct IPA asset only.

## 9. Saving time / avoiding traps

- One fast **compile-only** run before expensive full build catches 90% errors.
- Keep decompile/compile fixes as scripted patches, never one-off manual edits.
- Verify original vs port data directly (text keys, fonts, colors) — don't trust
  extraction success counts alone.
- Test harness bugs can look like game bugs (e.g. `Math.random=0.5` degenerate
  polygon in touch test; stale python server on port).
- When user says they'll test on device, stop adding local tests; deliver IPA.
- Reinstall on iOS wipes app data (game configs, saves).
- Phone storage/RAM are fragile: stream large JSON with mmap/line scans, don't
  load 300 MB JSON or download 900 MB IPAs while doing other heavy I/O; resume
  downloads with `curl -C -`; split large transfers into parallel parts.
- Public SSH tunnel URLs rotate; refresh from source, don't trust stale address.
- If a build fails at a step, fetch that job's full log and patch only the
  concrete error, push, rerun; verify next green step's logs for the fix marker.
