---
name: faithful-reconstruction
description: Use whenever reconstructing, porting, or re-implementing an existing application from its shipped artifacts — binaries, decompiled code, assets, databases, resources, save files, or observed runtime behavior. Enforces evidence-backed reconstruction (no placeholders, no invented behavior, no simplified approximations) and a verified/partial/unknown evidence ledger with a hard definition of done.
---

# Faithful reconstruction doctrine

The goal is to **reconstruct the original application as it actually is**, not to
design a new application inspired by it. Every screen, number, string, and
transition must trace back to something observed in the original artifact or in
its runtime behavior.

This skill is the policy layer. Tooling lives in the `reverse-engineer-anything`
(REA) skill; engine-specific recipes (Unity, IL2CPP, Cocos2d-x, Electron/Phaser,
Wine) live in `ios-port-playbook`. Read this first, then the engine skill.

## 1. Non-negotiables

1. **No placeholders, prototypes, mocks, stubs, or dummy data** in anything
   presented as the reconstruction. A grey box that "will be replaced" is a bug.
2. **Do not invent functionality or behavior** that evidence cannot support.
3. **Investigate before implementing.** Executable, decompiled functions, assets,
   databases, resources, and observed behavior come first; code second.
4. **Reconstruct, don't redesign.** If the original does something awkward, keep
   the awkward thing.
5. **Preserve the original presentation**: layout, dimensions, spacing,
   typography, colors, animation timings, transitions, interaction order.
6. **Trace before re-implementing.** Identify the original function, its callers
   and its data, then recreate that logic — not a lookalike from the outside.
7. **Reuse original assets.** Extracted textures, fonts, audio, shaders, and
   localization tables. Never substitute generated or "close enough" graphics.
8. **Never flatten complexity into an approximation.** If the original has a
   full state machine, build the state machine.
9. **Keep an evidence ledger** with three states: verified / partially
   understood / unknown (see §3).
10. **Never claim something is recovered or implemented without evidence and a
    test that exercised it.** "Should work" is not a status.
11. **When evidence is incomplete, investigate more — do not fill the gap with a
    guess.** A marked unknown is acceptable; a silent invention is not.
12. **Compare against the original** wherever reference material exists
    (screenshots, capture, second device, video, logs, data dumps).
13. **Implement complete functionality**, not merely a convincing interface.
14. **Preserve data-structure compatibility** — file formats, save layouts,
    database schemas, key names, enum values, protocol messages.

## 2. Order of investigation (cheapest evidence first)

Work down this ladder and stop at the first level that answers the question:

1. **Inventory the artifact** — bundle layout, `Info.plist`/manifest, version,
   architecture, frameworks, embedded archives, asset catalogs, databases.
2. **Metadata & strings** — `strings`, symbols, class lists, resource names,
   localization tables, log messages, error codes, URLs, SQL schema.
3. **Data & assets** — unpack archives, dump DB schemas and rows, decode
   textures/atlases, parse scene/prefab/level files. This alone often reveals
   exact dimensions, timings, and text.
4. **Code** — decompile/disassemble the functions the evidence points at
   (entry points, handlers, state machines), then their callers. Read only the
   neighborhood you need; expand outward when a relationship is unclear.
5. **Runtime** — instrumented run, debugger, Frida hooks, logs, network capture,
   memory dumps. Use when static evidence is ambiguous or when timing/interaction
   behavior must be confirmed.

Record *what you looked at* and *what it proved* at each step. Evidence that
cannot be pointed at (file + offset / symbol / table / screenshot) does not count.

## 3. The evidence ledger

Maintain one ledger per project (template:
`references/evidence-ledger-template.md`). Three buckets only:

| Bucket | Meaning | Allowed in shipping code |
|---|---|---|
| **Verified** | Reproduced in the reconstruction *and* confirmed against original evidence (static or runtime). | Yes |
| **Partial** | Direction and shape known; details, edge cases, or constants still unconfirmed. | Only with the gap called out explicitly in the ledger and to the user |
| **Unknown** | Not yet investigated, or investigated and unresolved. | No — keep investigating, or disable the path and say so |

Rules for the ledger:
- Every feature/row names its evidence (symbol, offset, table, capture, screenshot).
- Moving an item to **Verified** requires the test that proved it, not just code.
- An item may never move *up* without new evidence. Silence is not promotion.
- The ledger is the source of truth for status reports; percentages and "done"
  claims are derived from it, never from vibes.

## 4. Anti-patterns (instant rejection)

| Temptation | Do instead |
|---|---|
| "The original probably scales this" | Measure it: asset dimensions, layout constants, decompiled math |
| Rebuild the UI from a screenshot by eye | Extract the real layout/values; screenshot is a *check*, not a source |
| Swap a hard feature for a simplified loop | Reproduce the real state machine from the code path |
| Invent strings/colors/fonts that look close | Pull them from localization tables, assets, and theme data |
| Hardcode a magic number that "feels right" | Find the constant in the binary or config; if absent, mark it unknown |
| Say "implemented" after it compiles | Only after it ran and matched original behavior |
| Skip an awkward original behavior | Keep it — fidelity beats taste |
| Replace original assets with generated ones | Reuse extracted assets; generated art only if the user explicitly approves it |

## 5. When evidence runs out

Never guess silently. Choose, in this order:

1. **Dig deeper** — another artifact, an older/newer build, a related platform
   build, a data dump, runtime instrumentation.
2. **Ask the user for reference material** — a capture, video, screenshot set,
   save file, or access to a running original.
3. **Mark it Unknown** in the ledger and keep the code path disabled or clearly
   separated, then tell the user exactly what is missing and what it blocks.

If a decision must be made to keep moving, label it as an assumption in the
ledger with the alternative you rejected.

## 6. Verification loop

For each reconstructed unit:

1. Reproduce it from evidence (not from memory of similar apps).
2. Run it against the original's own data (original save/DB/assets) — it must
   load, not merely not crash.
3. Compare outputs: same strings, same numbers, same layout metrics, same order
   of operations, same animation timing.
4. Diff deliberately: list every visible or behavioral difference and classify
   it (bug / unknown / intentional platform adaptation). Platform adaptations
   (input model, safe areas, screen aspect) are allowed only when named.
5. Record the result in the ledger.

## 7. Definition of done (all must be true)

- [ ] Implementation is backed by named evidence in the ledger.
- [ ] Original behavior reconstructed, including edge cases and failure paths.
- [ ] Exercised with original data and compared against the original.
- [ ] No placeholders, stubs, invented assets, or invented strings remain.
- [ ] Data formats/schemas/keys compatible with the original.
- [ ] Remaining differences are listed, classified, and disclosed.

A feature that fails any box is **partial**, not done. Say so plainly.

## 8. Reporting to the user

Keep reports in this shape so status is never ambiguous:

- **Verified** — what was proven, and by which evidence.
- **Partial** — what works, what is still missing, what would settle it.
- **Unknown / not started** — the blocker and the next investigation step.
- **Deviations** — anything intentionally different, and why.

Do not dress up partial work as complete, and do not present a rebuilt interface
as the original when the original code or UI was never run.

## 9. Interaction with the rest of the setup

- Track work with the `task-progress` skill (`set-progress.sh`); the ledger is
  what makes a `done` claim legitimate.
- Use `reverse-engineer-anything` / REA for actual extraction and decompilation;
  save Evidence and cite it in the ledger.
- Use `ios-port-playbook` for engine-specific pipelines and iOS packaging rules.
- Project-specific findings go in
  `~/.local/share/opencode/files/memory/projects/<name>/`, not in this skill.
