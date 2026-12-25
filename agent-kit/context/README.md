# context/ — project reference docs (read as needed)

These files were copied from the main agent's project memory and the shared agent refs. Some
were written before the latest status updates — check `../SESSION_CONTEXT.md` for the current
state first.

| File | Content | Notes |
|---|---|---|
| `v12-unit-plan.md` | 20-unit v1.2 plan with acceptance checks + evidence | Status column stale for U9/U10/U15 (they are DONE per SESSION_CONTEXT) |
| `status.md` | Full project history: native port features, 3D intro tuning, deliveries | Long; latest section from Dec 23 |
| `evidence-ledger.md` | 3D intro visual fidelity ledger (verified / partial / unknown) | Reference for disclosures |
| `agent-orchestration.md` | Orchestration notes (5 agents on one GHA host, egress/VPN notes, escalation) | Dec 24 18:31 UTC |
| `v12-delta-evidence.md` | Hash/delta evidence: phone vs Mac v1.2, resource parity, delta list | U1 evidence |
| `v12-inventory.md` | Mapping of WB screens/widgets and Rules/GameData/MatchWorld APIs | U2 evidence |
| `v12-settings-ui-notes.md` | Settings rows/defaults/ranges + WB_Setting UI notes | U5/U6/U7 evidence |
| `u15_audit.md` | Text/version audit: 1.2 text tables, zh-Hant strings, keys | U15 evidence |
| `release_notes.md` | Earlier public release notes | Stale (says Ver.1.0.0 / simplified match) |
| `validate_ipa.sh` | IPA validator script used for U19 | Run with IPA path |
| `user-preferences.md` | Full user preferences (includes other projects) | Relevant rules also in ../AGENTS.md |
| `SESSION_CONTEXT_2026-12-24.md` | Previous 10-agent session context snapshot | Historical |

Phone paths mentioned inside these docs (`/var/jb/...`) are NOT accessible from the Mac agent
workspace; use them only as reference names. Historical screenshots/dumps live in
`/var/jb/tmp/goddess/` on the phone.
