# Open Protocol Changelog

Chronological log of every change affecting **Fallout Forecast**'s native multiplayer protocol (`Net.PROTOCOL`) or **Open Protocol** (Common, Thin, and Full tiers). Newest entries are first.

> **For agents updating an existing client:** Find the latest entry your client already implements (by date, `v`, or `game_protocol`), then read every newer entry above it. Each entry lists exact wire/RPC/behavior deltas and concrete **Client action** steps.
>
> **For agents editing the server or game:** Any change to `Net.PROTOCOL`, Open Protocol `v`, `@rpc` signatures/paths/payloads, Thin/Full messages, binary layouts, Variant mappings, error strings, limits/timeouts, or game-data IDs/markers **MUST** add a new entry at the top of this file in the same commit/PR (see root `CLAUDE.md` / `AGENTS.md`).

## Entry template

```markdown
## YYYY-MM-DD — Short summary (`<commit or PR>`)

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `19`
- **Tiers affected:** Common | Thin | Full | Server config
- **Breaking:** No | Yes (explain)
- **Changes:**
  - Exact message, RPC, field, limit, error string, or catalog delta.
- **Client action:**
  - **Thin:** None | concrete update steps.
  - **Full:** None | concrete update steps (note if `open-protocol-schema.json` / `game-data.json` / `level-markers.json` changed).
- **Docs updated:** `spec-common.md`, `spec-full.md`, etc.
```

---

## 2026-12-07 — Protocol 24: legacy unlock RPCs removed (`t3/protocol-v24-core-cleanup`)

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `24`
- **Tiers affected:** Common (one error string), Full (RPC set and signatures). Thin messages are unchanged.
- **Breaking:** Yes, for Full. Removing RPCs renumbers the RPC ids on `GameManager` and `Main/RunLoot`, so the server rejects v23 Full clients with `UPDATE REQUIRED (v24, YOU HAVE v23)`.
- **Changes:**
  - Removed `GameManager._weapon_unlocked(weapon_name: String)`.
  - Removed `Main/RunLoot._discover(run: int, id: String)`.
  - `Main/RunLoot._snapshot(run, rows, effects, found, chosen)` → `_snapshot(run: int, rows: Array, effects: Array, chosen: bool)`. The always-empty `found` array is gone, so `chosen` is now argument 3 (it was argument 4).
  - `Net._request_cosmetic(color: int, skin: int, unlocked: Array = [])` → `_request_cosmetic(color: int, skin: int)`.
  - `Net._hello` JSON is now `{"name","color","skin"}`. The server ignores unknown keys, so a leftover `colors` field is harmless.
  - Common: the Full-tier hello no longer fails with `full tier unavailable`. The Full tier is always compiled into the server. `Full tier server is not active` and `Server is not accepting connections` still apply.
  - Generated RPC count: 99 → 97. `GameManager` has 16 RPCs and `Main/RunLoot` has 11. The generator now marks `GameManager._request_ready` and `_request_tape_choice` as client → server.
  - `WeaponHolder._shot_fx`, `WeaponHolder._private_state`, and `GameManager._finish` explicitly pass plain untyped `Array` / `Dictionary` containers on the wire (no Godot typed-container binary headers).
  - `level-markers.json` was regenerated. Only auto-named shelter `@Area3D@N` paths changed numbering; their positions did not change.
- **Client action:**
  - **Thin:** None.
  - **Full:** Target `game_protocol` `24` and reload the RPC ids from the regenerated `open-protocol-schema.json`. Drop the handlers for `_weapon_unlocked` and `_discover`. Read `chosen` from argument 3 of `RunLoot._snapshot`. Send `_request_cosmetic` with two arguments. Stop sending `colors` in `_hello`; it is optional. Do not address shelter areas by their auto-generated `@Area3D@N` names.
- **Docs updated:** `spec-full.md` (handshake JSON, cosmetic RPC, late-join snapshot, RunLoot table, worked `_hello` bytes), `spec-common.md`, `client-responsibilities.md`, `game-reference.md`, `open-protocol-schema.json`, `rpc-catalog.md`, `game-data.json`, `level-markers.json`.

## 2026-12-04 — Cosmetics and firearms available from the start

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `23`
- **Tiers affected:** Thin (cabinet stock), Full (cosmetics, cabinet stock, and legacy weapon notifications).
- **Breaking:** No. RPC signatures, node paths, and payload layouts stay compatible.
- **Changes:**
  - The server accepts the legacy `_hello` JSON `colors` field and `_request_cosmetic` argument `unlocked` but ignores both. All 10 suit colours and 5 skins are available. The server still picks the next free colour on a clash.
  - Both cabinet firearm pools are eligible from wave 1, including cursed guns and the Disruptor's 5% special-bay roll.
  - `GameManager._weapon_unlocked` and `Main/RunLoot._discover` are idle compatibility RPCs. `Main/RunLoot._snapshot` keeps the `found` array and sends it empty. `GameManager/Feats._feat_event` continues to report achievement progress.
- **Client action:**
  - **Thin:** Keep rendering server-provided cabinet offers. Expect the full firearm pool from wave 1.
  - **Full:** Offer all colours and skins locally, honour the assigned look in `_push_roster`, and keep the legacy RPC signatures and snapshot argument. Ignore weapon discovery and unlock notifications. Use `_feat_event` for achievements only and render cabinet stock as received.
- **Docs updated:** `spec-full.md`, `game-reference.md`, `client-responsibilities.md`, `open-protocol-schema.json`, `rpc-catalog.md`.

## 2026-12-04 — Solid supply fixtures and district scavenging

- **Versions:** Open Protocol `v1` and `Net.PROTOCOL` `23`.
- **Tiers affected:** Thin and Full.
- **Breaking:** No. The existing RPCs, pickup fields, and catalog IDs carry the new behavior.
- **Changes:**
  - Supply cabinets and landed pallets block movement and world-layer rays. Cabinet pads retain their offsets. The airdrop pad is now at pallet-local `(0, 1.46, -0.78)`.
  - Each district starts with up to ten grounded Med Tins, Suit Patches, Decon Charges, and Ammo Boxes in its existing pickup stream. Starting at Wave 2, each Calm replaces up to two missing district pickups.
  - The `decon` and `ammo_box` flavors, including Ammo Boxes from airdrops, require an explicit claim within `2.55 m` and clear line of sight. Decon adds one shared charge. An Ammo Box fills the collector's carried ammo reserves. If the relevant supply is full, the pickup remains available.
- **Client action:**
  - **Thin:** Aim at items whose `item` is `decon` or `ammo_box` and send the existing Interact bit. `kind` remains `item` for `decon` and `ammo` for `ammo_box`. Use the server's `interact_prompt` for feedback.
  - **Full:** Handle `decon` and `ammo_box` rows with an empty encoded item as explicit pickups. Send `RunLoot._claim(run, id, expected_serial, slot)` and wait for authoritative updates and pickup removal. Use the new airdrop aim point and apply fixture collision in local movement prediction.
- **Docs updated:** `spec-thin.md`, `spec-full.md`.

## 2026-12-04 — Mutation draft moves after Calm (Mutation Roll phase is live again)

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `23` (unchanged)
- **Tiers affected:** Common, Thin, Full (phase sequence only; no message, RPC, or layout changes).
- **Breaking:** No. Clients that already handle every phase id and every `MutationRoll` RPC keep working.
- **Changes:**
  - Between waves the host now runs **Clearing → Calm → Mutation Roll (wave 2+) → Drizzle**. Wave 1 Calm still goes straight to Drizzle.
  - Calm no longer opens the draft and is never held: its timer counts down normally and ready-up (`GameManager._request_ready`, Thin button `1024`) works for the whole Calm. Ready-up stays unavailable during Mutation Roll.
  - `WeatherManager._receive_phase(new_phase = 1, wave, time_left)` (Mutation Roll) is sent again on wave 2+ after Calm ends, with `time_left = 16.0`. `MutationRoll._deal_rpc(enemy, dealt)` follows it, and the draft holds the phase until `_result_rpc` plus the 2.2 s result beat; the host then sends phase `2` (Drizzle) for the same wave.
  - The wave 2+ supply drop (`CrateManager._announce_drop` / `_airdrop_spawn`) now launches ~2.0 s after Calm starts instead of at the Calm phase change.
  - `game-data.json` → `weather.phases[1]` is now `"mutation_roll"` (was `"mutation_roll (legacy, never entered)"`).
  - Thin `weather.phase` still reports phase `1` as `"calm"`; `draft` / `draft_done` events are unchanged but now arrive after Calm instead of at its start.
- **Client action:**
  - **Thin:** None required. Expect `draft` after the Calm timer runs out (or everyone readies up) rather than at the start of Calm, and expect `phase_time_left` to restart while the draft is open.
  - **Full:** Treat phase id `1` as a live phase: show the draft when `_deal_rpc` arrives, hide the Calm/ready-up UI, and do not start a storm countdown into phase `1` (only Calm on wave 1 leads straight into Drizzle). Reload `game-data.json` if you display phase names.
- **Docs updated:** `CHANGELOG.md`, `spec-full.md`, `spec-thin.md`, `client-responsibilities.md`, `game-reference.md`, `game-data.json`, `open-protocol-schema.json`, `rpc-catalog.md`.

## 2026-12-04 — Gun Upgrade Workbench on Supply Cabinets & Tier 3 (`PROTOTYPE`)

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `23`
- **Tiers affected:** Common, Thin, Full. Thin keeps the same message layouts (`slots[].mag` now reports the tier-scaled magazine capacity).
- **Breaking:** Yes for Full clients. `Net.PROTOCOL` bumped `22 → 23`; items now span four tiers (`0..3`), `CrateManager._hold_request` accepts `mode = "upgrade"`, and firearm tier scaling now affects fire rate, reload time, and magazine capacity in addition to damage.
- **Changes:**
  - Every Supply Cabinet now mounts an **Upgrade Workbench** pad (`mode = "upgrade"`) at cabinet-local offset `(0.68, 0.56, -0.58)` (radius `2.8 m`, `0.6 s` hold, `0.48 s` host minimum).
  - `GameManager/CrateManager._hold_request(run, key, mode, step, offer_serial)` now accepts `mode = "upgrade"` with `offer_serial` set to the held firearm's `ItemInstance.serial` (prevents upgrading the wrong weapon after a mid-latency slot switch). Host validates that the station is a cabinet (not an airdrop), the player is `ok` within reach and line of sight, no pouch is active, the selected slot holds a firearm matching `offer_serial` with `tier < 3`, and `scrap >= UPGRADE_PRICES[tier]`.
  - Upgrade costs (`ItemCatalog.UPGRADE_PRICES`): **`20`** (`0 → 1`), **`35`** (`1 → 2`), **`55`** (`2 → 3`) scrap. Works on all 15 firearms, including cursed firearms (`CURSED +1/+2/+3`) and the legendary `disruptor` (`LEGENDARY +1/+2/+3`).
  - New firearm tier `3` (`PROTOTYPE`, `#9eff6e`) and updated per-tier multipliers across tiers `[0, 1, 2, 3]` (`STANDARD`, `TUNED`, `OVERCLOCKED`, `PROTOTYPE`):
    - Damage (`DAMAGE_SCALE`): `[1.00, 1.18, 1.38, 1.62]` (applies to hitscan, projectile hits, blasts, and DOT zones)
    - Fire rate (`FIRE_RATE_SCALE`): `[1.00, 1.06, 1.13, 1.22]` (`effective_fire_interval = fire_interval / FIRE_RATE_SCALE[tier]`)
    - Reload speed (`RELOAD_SPEED_SCALE`): `[1.00, 1.10, 1.22, 1.35]` (`effective_reload_time = reload_time / RELOAD_SPEED_SCALE[tier]`)
    - Magazine capacity (`MAG_BONUS`): `[0.0, 0.15, 0.30, 0.50]` via `effective_mag(base, tier) = base` if `tier == 0` else `max(base + tier, ceil(base * (1.0 + MAG_BONUS[tier])))`.
  - On upgrade, the host deducts scrap, increments `item.tier`, tops off `item.count` to the new enlarged `effective_mag` for free, cancels any in-flight reload/charge, sends `_private_state` and `_equip_state`, and broadcasts `CrateManager._reveal(run, key, item.id, item.tier, "UPGRADED")` (triggers workbench sparks and the `gun_upgrade` spatial audio cue).
  - Thin snapshots (`snap.you.slots[].mag`) now report the tier-scaled `effective_mag` instead of raw `WeaponData.mag_size`.
- **Client action:**
  - **Thin:** No wire changes; `welcome.game_protocol` is now `23`. Continue aiming at the lower-right workbench pad and holding interact as before; use `snap.you.slots[].mag` directly for HUD magazine capacity.
  - **Full:** Send `23` in `Net._hello`. Load regenerated `open-protocol-schema.json` and `game-data.json` (new top-level `upgrades` section). Render the upgrade pad at `(0.68, 0.56, -0.58)` on cabinets and send `CrateManager._hold_request(run, key, "upgrade", "begin"|"finish"|"cancel", held_serial)`. Update local weapon pacing, reload prediction, and HUD magazine bars to use `tier` `0..3`, `effective_fire_interval`, `effective_reload_time`, and `effective_mag`. Handle `CrateManager._reveal` with `title == "UPGRADED"` for workbench sparks and `gun_upgrade` audio.
- **Docs updated:** `CHANGELOG.md`, `spec-common.md`, `spec-full.md`, `game-reference.md`, `client-responsibilities.md`, `open-protocol-schema.json`, `rpc-catalog.md`, `game-data.json`.

## 2026-12-04 - Four cabinet bays, supply drop opening cue, and district-only voting

- **Versions:** Open Protocol `v1`; `Net.PROTOCOL` `22`.
- **Tiers affected:** Full and Thin. Thin keeps the same message layouts.
- **Breaking:** Yes for Full clients. Cabinet stock now has four offers, and the drop removal RPC takes a second argument.
- **Changes:**
  - `CrateManager._stock` and `_snapshot` carry four offers per cabinet in standard gun, special gun, gear, and heals order. Each offer remains `[item_id, tier, price_scrap, offer_serial]`.
  - `_hold_request` now accepts `offer_4`. Offer pad offsets are `x = [-0.705, -0.235, 0.235, 0.705]`, `y = 1.25`, `z = -0.58`, in cabinet-local space. Ammo retains its pad.
  - For Med Tin and Suit Patch, `_shot_fx` marks the start of a 0.5 s use. Host vitals and inventory update when the use completes.
  - Players below y = -20 m return to their original spawn via the existing reliable `_teleport` and transform relay.
  - Map votes accept only available district IDs. A `"random"` vote is ignored like any unknown ID. Ties and the default map still resolve as before.
  - `CrateManager._remove_drop(run: int, opened: bool)` is still reliable and authority-only. `opened` is true when a player opened the pallet and false when it expires.
- **Client action:**
  - **Thin:** Offer only ids in the server map list. Continue sending the interact bit as before. `welcome.game_protocol` is now 22.
  - **Full:** Offer only ids in the server map list. Send 22 in `Net._hello`. Read all four offers, render the updated pad offsets, and send `offer_4` with its corresponding serial when buying heals. Read the new boolean on `_remove_drop` and play the spatial pallet-opening sound when true. Wait for the authoritative consumable result and apply fall recovery teleports.
- **Docs updated:** `spec-common.md`, `spec-full.md`, `spec-thin.md`, `game-reference.md`, `client-responsibilities.md`, and generated reference files.

## 2026-12-03 — Maple Hollow layout pass: creek exits, drain and spawn markers moved

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `21` (not bumped: no RPC, payload or node path changed)
- **Tiers affected:** Full (level geometry and markers). Thin: none.
- **Breaking:** No. Only marker positions and level geometry changed. Markers keep their node names and paths.
- **Changes:**
  - `maple_hollow` `drain_spawn` positions (x, z; y 0.06 unless noted):
    - `Grate` (-39, -34) → (-33, -30.5)
    - `Grate3` (-39, 30) → (-31.5, 42.5)
    - `Grate4` (-46.75, -28) → (-46.2, -21), y -2.76, at the foot of a creek bank cut
    - `Grate5` (-46.75, 5.5) → (-46.2, 9), y -2.76, at the foot of a creek bank cut
    - `Grate7` (4.5, 28) → (6, 17)
    - `Grate8` (38, 17.5) → (41, 12)
  - `maple_hollow` `EnemySpawn4` moved from (-59, -58) to (-56.5, -59.5).
  - `maple_hollow` shelter areas `Culvert` and `Culvert2`: the centre y changed from -1.58 to -1.40 and the height from 2.42 to 2.10 (x, z and the other sizes are unchanged). They now sit over dry concrete aprons.
  - The `CreekWater` puddle-layer (layer 5) area no longer covers z -34 ± 5.4 or z 32 ± 5.4 under the two culverts, so players standing on an apron are not `in_puddle`.
  - New collision geometry:
    - four dirt ramps (bank cuts) from the east bank down into the creek at z -52, -21, 9 and 50
    - two flush log crossings over the creek at z -57.5 and 56.5
    - a back gate in the cemetery's north wall (x 44 to 50), with a spur wall closing the old north-east strip
    - 30 spruce thickets, each a round collider of radius 1.3 (none of them shelter)
  - The Maple Hollow canopy `shelter_areas` entries (generated `@Area3D@N` names) were renumbered and some repositioned because forest trees moved. The count is unchanged. Only the `maple_hollow` block of `level-markers.json` was regenerated.
- **Client action:**
  - **Thin:** None.
  - **Full:** Reload `level-markers.json` if you cache Maple Hollow marker positions or shelter and puddle volumes for local exposure checks. Rebuild any exported Maple Hollow collision or navmesh from the current `levels/maple_hollow/level_maple_hollow.tscn`. Look up canopy areas by position, not by their generated names.
- **Docs updated:** `level-markers.json` (`maple_hollow` block regenerated).

## 2026-12-03 — Harbor Point layout pass: spawn, drain, crate and puddle markers moved

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `21` (not bumped: no RPC, payload or node-path format changed)
- **Tiers affected:** Full (bundled Harbor geometry and markers). Thin: none.
- **Breaking:** No. Clients that ship their own copy of Harbor geometry or `level-markers.json` show the old layout until they re-export.
- **Changes (map `harbor`, `level-markers.json` regenerated):**
  - `enemy_spawn`: 15 → 14 markers, all moved to the district edge, at least 12 m from every shelter area: `(-48,-60.5) (-38,-59.5) (-27,-61.5) (33,-59.5) (60.5,-53) (62.5,-23) (59,-4) (62,60) (31,62.5) (0.5,60.2) (-23.5,62.8) (-36,53) (-61.5,-13) (-62,10.5)` (x, z; y 0.08). Node names `EnemySpawn` … `EnemySpawn14`; `EnemySpawn15` no longer exists.
  - `drain_spawn`: all 10 moved (same names `Grate` … `Grate10`): `(-26,-16) (-8,-17) (22,-15) (34,-7) (-60,-5) (-61,-45) (44,-62) (-9.5,62.5) (28,24.5) (8,-19.5)` (y 0.02).
  - `crate_spawn`: `CrateSpawn8` (8.9, 23) → (9.5, 30.2), `CrateSpawn12` (14, 51) → (13.5, 49.5), `CrateSpawn13` (-49, 53) → (-44.5, 53.2).
  - `puddles`: `Pool4` (2,-32) r2 → (3,-27) r2; `Pool6` (55,-33) r3 → (58.5,-40) r2.4; `Pool9` (34,0) r2.8 → (36,-7) r2.6; `Pool13` (32,48) r3.5 → (40,50) r3; `Pool15` (44,54) r2.5 → (42,59) r2.2; new `Pool18` (-18,-47) r1.9. `sync_key` paths follow the names, so `_sync_puddles` dictionaries now carry 18 Harbor keys.
  - `shelter_areas`: canopies `WindbreakPine4/CanopyShelter` (59,-17) → (45,-18) and `WindbreakPine5/CanopyShelter` (7,51) → (-4,46).
  - Geometry (no marker): both hammerhead crane bases lost their 0.8 m plinth, so `CraneBase` shelters are walk-in at deck level. New collision: an evacuation gangway between West Pier and Rescue Pier at z 27.6–30.4 with a basin ramp up to it at x -42.9, 22 jersey barriers (1.05 m), 11 two-high crate piles (2.6 m), two railhead trailers backed onto the cannery north walls (z -57.4 to -55) and a 0.92 m packing line in the Cannery Packing Floor. The moored shrimp boat at (-46.5, 34) moved to (-46.5, 37.2).
- **Client action:**
  - **Thin:** None.
  - **Full:** Reload `level-markers.json` for Harbor (drop any cached `EnemySpawn15`, add `Pool18`). Clients that export Harbor collision, navmesh or physics from `levels/harbor/level_harbor.tscn` must re-export it. The old crane plinths and the open water between the piers are gone, and the new cover blocks movement and shots.
- **Docs updated:** `level-markers.json` (Harbor block only; the other maps are unchanged).

## 2026-12-03 — Pinecrest layout pass: moved spawn, drain and puddle markers

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `21` (not bumped: no RPC, payload or node path changed)
- **Tiers affected:** Full (level data), Server config. Thin is unaffected.
- **Breaking:** No. Node names and paths are unchanged; only positions moved, so `WeatherManager._sync_puddles` keys (`/root/Main/Level/Puddles/<name>`) still match.
- **Changes:** (`docs/open-protocol/level-markers.json`, map `pinecrest`)
  - `enemy_spawn` `CulDeSacNorth`: `(-8, 0, -62)` → `(3, 0, -63.5)` (was inside the `HouseNorthWestCarport` shelter; now behind House North at the north fence).
  - `drain_spawn` (names keep their old coordinate suffixes): `Drain-40_4` `(-40, 0, 4)` → `(-38, 0, -3)`; `Drain-12_-4` `(-12, 0, -4)` → `(-16, 0, -3)`; `Drain14_4` `(14, 0, 4)` → `(17, 0, -1)`; `Drain46_-4` `(46, 0, -4)` → `(55, 0, -2)`; `Drain-50_8` `(-50, 0, 8.5)` → `(-48, 0, 0.5)`.
  - `puddles` (same `max_radius`, grow and dry times): `LotE` `(16, 0, 40)` → `(31.5, 0, 22)`; `Park` `(-40, 0, -36)` → `(-44, 0, -17.5)`.
  - New static collision (server-side, not markers): interior cover built by `props/borders/pinecrest/pinecrest_border.gd` (`_build_combat_cover`), side/back doors cut into the three Pinecrest garages, and a re-baked Pinecrest NavigationMesh. Shelter areas, crate spawns, decon showers, vending stations, player spawns and the boss anchor did not move.
- **Client action:**
  - **Thin:** None.
  - **Full:** Reload Pinecrest marker positions from the regenerated `level-markers.json` (drains, `CulDeSacNorth`, puddles `LotE` and `Park`). If you ship your own Pinecrest collision or navmesh for client-side prediction, re-export it; server collision is authoritative either way.
- **Docs updated:** `level-markers.json` (Pinecrest drain/enemy spawn and puddle positions only).

## 2026-12-03 — Tarp removed

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `21` (ships in the same release as replicated crouch below, so no separate bump)
- **Tiers affected:** Common, Thin, Full, Native.
- **Breaking:** Yes for Full and native clients (an `_apply_vitals` argument was removed). Thin wire layout is unchanged.
- **Changes:**
  - The Tarp utility is gone. Removed RPCs: `Main/Players/P_<id>._grant_tarp()`, `_push_tarp(value: bool)`, `_apply_tarp(value: bool)`.
  - `Main/Players/P_<id>._apply_vitals` is now `(hp: float, suit: float, new_state: String, bleed: float, max_hp: float = 100.0, charge: float = 0.0, invuln: bool = false)`. The 5th argument `tarp: bool` was removed, so later arguments move up one position.
  - Supply flavor `tarp` no longer spawns (removed from `rare_items` in crate loot), and ping kind `tarp` is no longer accepted.
  - Players no longer carry a layer-4 `TarpShelter` area. Shelter comes from level shelter areas, roofs, canopies, Shield Domes and Umbrella Stands.
  - Thin held-input bit `128` (formerly "use utility" / tarp toggle) is reserved and ignored.
- **Client action:**
  - **Thin:** Stop sending bit `128` (harmless if you do). Remove any tarp UI and the `tarp` supply/ping handling.
  - **Full:** Decode `_apply_vitals` with the new 7-argument layout (`max_hp` is now argument 5). Drop `_grant_tarp` / `_push_tarp` / `_apply_tarp` handlers and the per-player tarp shelter cylinder in exposure checks. Load the regenerated schema.
- **Docs updated:** `spec-thin.md`, `spec-full.md`, `client-responsibilities.md`, `open-protocol-schema.json`, `rpc-catalog.md`, `level-markers.json` (regenerated; auto-generated canopy area names renumbered).

## 2026-12-03 — Replicated player crouch

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `21`
- **Tiers affected:** Common, Thin, Full, Native.
- **Breaking:** Yes for Full and native clients. Thin v1 clients can read the same snapshot fields and binary layout.
- **Changes:**
  - `Main/Players/P_<peer_id>._push_transform` (owner → host) and `_relay_transform` (host → run peers) now take `(pos: Vector3, yaw: float, pitch: float, vel: Vector3, crouch: bool)`. The fifth argument is required. Both RPCs stay `any_peer`, `call_remote`, unreliable ordered on channel 0, with the existing 20 Hz updates. The host accepts pushes from the owning peer, clears crouch outside `ok`, and sends the current transform and crouch of each other player when a peer completes run loading.
  - Thin `snap.players[].crouch` is now a JSON boolean and binary u8 (`0` or `1`) for players of all tiers. `null` / `2` was the unknown sentinel for Full and native players on older servers. The field stays at the same offset. Held input mask `8` and `you.crouch` (binary `you.flags` bit 3) retain their format.
  - `welcome.game_protocol` is `21`. The old-version rejection is `"UPDATE REQUIRED (v21, YOU HAVE v20)"` for a client that sends `20`.
- **Client action:**
  - **Thin:** Keep sending held bit `8` for crouch. Use the boolean / u8 to animate any teammate. Keep accepting `null` / `2` when supporting older servers. Players outside `ok` have crouch cleared.
  - **Full:** Send `21` in `Net._hello` and append your current crouch boolean to every transform push, including `false` while standing or outside `ok`. Read argument five of each remote transform relay, including during initial run sync. Use it for stance and velocity for idle vs. crouch-walk. The server still owns vitals and combat hit detection. Load the regenerated schema and game data.
- **Docs updated:** `spec-common.md`, `spec-thin.md`, `spec-full.md`, `client-responsibilities.md`, `game-reference.md`, `KNOWN_ISSUES.md`, `conformance.md`, and the generated schema, RPC catalog, and game data.

## 2026-12-03 — Shot pacing: jitter-tolerant host check; `_private_state.cooldown` is now the weapon-switch delay

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `20` (not bumped: no signature or layout changed, and old clients keep working)
- **Tiers affected:** Full, Native (dedicated server behavior)
- **Breaking:** No.
- **Changes:**
  - `HOLDER._request_shot` from a remote owner is no longer refused just because the host's copy of the fire cooldown hasn't run out. That copy starts half a round trip late, so jittered or bunched shots were dropped. The host now paces remote shots with real-time credit: it refills one second per second up to `fire_interval + 0.2 s`, and each accepted shot spends one `fire_interval` (× 0.8 with Reflex Tendons). A shot may land up to 0.2 s early, but the long-run rate still can't beat `fire_interval`.
  - A shot is refused while the weapon-switch delay is running: 0.22 s after selecting a slot, 0.18 s after selecting a pouch, 0.25 s after a swap that changes the held item.
  - `HOLDER._private_state(..., cooldown)`: `cooldown` is now that weapon-switch delay (usually `0`), not the host's fire cooldown.
  - The `"charge"` action from a remote owner is accepted up to 0.2 s before the host's copy of the fire cooldown ends.
- **Client action:**
  - **Thin:** None.
  - **Full:** Run the fire cooldown locally from the moment you send each shot, and send held automatic fire every `fire_interval` without waiting for answers. Treat `cooldown` in `_private_state` as a minimum (`local = max(local, cooldown)`) instead of overwriting your timer. Optionally take one round off the held item's count for each shot you've sent that hasn't come back as your own `_shot_fx` yet, so you don't fire past an empty magazine.
- **Docs updated:** `CHANGELOG.md`, `client-responsibilities.md` (§6), `spec-full.md` (`_private_state` row)

## 2026-12-02 — Thin `pause` message; pause ends when its player leaves; server keeps its heartbeat while paused

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `20`
- **Tiers affected:** Thin, Full, Native (dedicated server behavior)
- **Breaking:** No. New Thin message type in both directions (compatible under spec-common §1 "Unknown data"); no RPC signature, path or payload changed.
- **Changes:**
  - Thin S → C `{"t":"pause","paused":bool,"by":string}` in state `run` whenever the squad pause changes, and once on entering `run` while the squad is paused. `by` is the roster name of the player who paused (`""` when `paused` is `false`).
  - Thin C → S `{"t":"pause","paused":bool}` in state `run` pauses or resumes the squad for everyone. A request that matches the current state, a non-bool `paused`, or one outside `run` is ignored.
  - The server now remembers which peer set the pause. When that peer leaves the roster (any tier: `leave`, socket close, disconnect), the pause is cleared and `GameManager._sync_pause(false, "")` is broadcast (Thin: `pause` with `paused:false`).
  - `GameManager._request_pause_rpc(paused, who)`: the server now names the pause after the sender's roster name; `who` is only used if the sender is not in the roster.
  - The dedicated server's own loop (heartbeat, status log, run timers) keeps running during a squad pause. Before this, a pause longer than about a minute stopped the heartbeat file and the container healthcheck failed.
- **Client action:**
  - **Thin:** Optional. Show a pause overlay when `pause` arrives with `paused:true` (snapshots keep arriving but the world is frozen), hide it on `paused:false`, and offer a resume control that sends `{"t":"pause","paused":false}`. Clients that ignore `pause` keep working.
  - **Full:** None required. Expect `_sync_pause(false, "")` when the player who paused disconnects, and expect `who` in `_sync_pause` to be that player's roster name.
- **Docs updated:** `CHANGELOG.md`, `spec-thin.md` (§1, §3, §10), `client-responsibilities.md` (§11 pause)

## 2026-12-02 — Squad pause no longer outlives its run; late joiners receive it

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `20`
- **Tiers affected:** Full, Native (dedicated server behavior)
- **Breaking:** No. No RPC signature, path or payload changed.
- **Changes:**
  - Dedicated server `_reset()` clears `GameManager.global_paused` and broadcasts `GameManager._sync_pause(false, "")`. Before this, a pause requested during a run stayed set on the server for every later run, which froze the game and made `_grant_starter` refuse every kit (`can_act()` is false while the tree is paused).
  - The run catch-up (`_sync_run_to_peer`) now sends `GameManager._sync_pause(true, paused_by)` to a joining peer while the squad is paused, right after `GameManager._sync_decon`.
- **Client action:**
  - **Thin:** None.
  - **Full:** Handle `GameManager._sync_pause` during catch-up (it may now arrive before `Net._confirm_run_ready`).
- **Docs updated:** `CHANGELOG.md`, `spec-full.md` (§5 catch-up order), `client-responsibilities.md` (§11 pause)

## 2026-12-01 — Ammo economy: doubled reserve caps (`game-data.json`)

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `20`
- **Tiers affected:** Full (`game-data.json`), Common (pickup behavior)
- **Breaking:** No. No RPC, message or payload changed.
- **Changes:**
  - `game-data.json` → every `reserve_cap` doubled: shell 72, rifle 400, nail 240, water 240, cell 160, shaft 20, fuel 200, radio 24, rocket 20, revolver 72.
  - Server-side only: an infected `ammo` pickup now refills every player who is `ok` or `downed`; each pickup gives the larger of 40% of a magazine or 15% of the reserve cap; Clearing raises every carried ammo type to at least half its cap; each airdrop holds an `ammo_box` per player; the infected bonus-drop chance is 5% × players ÷ the enemy-count scale.
- **Client action:**
  - **Thin:** None. Reserves still arrive in your snapshots.
  - **Full:** Re-read `reserve_cap` from `game-data.json` if you show reserve bars or clamp reserves locally. Reserves still arrive via `_private_state`.
- **Docs updated:** `game-data.json`

## 2026-12-01 — `Net.PROTOCOL` 20: Cumulus sac orbit angle in `BossCumulus._sync`

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `20` (was `19`)
- **Tiers affected:** Full, Native
- **Breaking:** Yes for Full and native clients: `game_protocol` is now `20`, and `_sync` has a fifth argument. Thin is unaffected (Thin snapshots carry no boss data; `v` stays `1`).
- **Changes:**
  - `Main/Enemies/BossCumulus._sync(pos: Vector3, parts: Array, sacs: int, burn: float)` → `_sync(pos: Vector3, parts: Array, sacs: int, burn: float, orbit: float)`. Still reliable, channel 0, `authority`, 10 Hz to peers in the run.
  - `orbit` = the host's sac orbit angle in radians, in `[0, TAU)`. Sac `i` sits at `(cos(orbit + i·TAU/3)·5, -1.2, sin(orbit + i·TAU/3)·5)` in boss-local space (the boss node is scaled 1.42). The angle now advances continuously at `0.55 + 0.22·(3 - sacs)` rad/s, so it no longer jumps when a sac pops.
  - Before this, every peer derived the angle from its own spawn time, so clients (late joiners most of all) saw the sacs somewhere other than where the host checked hits.
  - Host-side: client shots at boss parts rewind the boss center by the usual rewind + 120 ms and the sac orbit by the usual rewind only.
  - `Net._reject` text for old clients: `"UPDATE REQUIRED (v20, YOU HAVE v19)"`.
- **Client action:**
  - **Thin:** None.
  - **Full:** Send `20` in `Net._hello`. Decode the fifth `_sync` argument; keep a local angle, advance it each frame at the rate above, and ease toward the received `orbit` (snap if it is more than about 0.6 rad off). Regenerated `open-protocol-schema.json`, `rpc-catalog.md`, `game-data.json` (`game_protocol: 20`). The `transcripts/` files were captured at protocol 19; only their `game_protocol` number differs.
- **Docs updated:** `spec-common.md`, `spec-full.md`, `spec-thin.md`, `client-responsibilities.md`, `game-reference.md`, `open-protocol-schema.json`, `rpc-catalog.md`, `game-data.json`

## 2026-12-01 — Player spawns moved under cover (Pinecrest, Maple Hollow)

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `19`
- **Tiers affected:** Full (`level-markers.json`), Common (spawn behavior)
- **Breaking:** No. Node names, paths and counts are unchanged; only positions moved.
- **Changes:**
  - `maps.pinecrest.player_spawn` `P1`–`P4`: from (±2, 0, 0.5 / 3) on open Main Street to x = -4, -2, 0, 2 at y 0, z 7.75, under the Block B awning.
  - `maps.maple_hollow.player_spawn` `PlayerSpawn`–`PlayerSpawn4`: from (-5.2 / -2.8, 0.08, 35 / 37.4) to (-8.5, 0.08, 40.2), (-10.5, 0.08, 40.2), (-9.5, 0.08, 41.7), (-12.5, 0.08, 39.8), under the Ranger Station porch roof.
  - Harbor spawns were already covered and did not move. Every player spawn now passes the roof ray (`roof_ray` in `game-data.json`) at the marker and 0.75 m around it.
- **Client action:**
  - **Thin:** None. The server places you.
  - **Full:** Re-copy `level-markers.json` if you bundle it. A stale copy only matters if you predict your own spawn position before the server's first transform.
- **Docs updated:** `level-markers.json`

## 2026-12-01 — Co-op balance pass: 30 s co-op bleed-out, `coop_bleed_out_time` in game data

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `19`
- **Tiers affected:** Common (game behavior), Full (`game-data.json`)
- **Breaking:** No. No RPC, message, payload or node path changed.
- **Changes:**
  - A downed player now starts with **30 s** of bleed-out in co-op (2+ players). Solo stays **20 s**. Rain and puddles still double the drain. The value still arrives in `_apply_vitals(..., bleed, ...)` and Thin `state` snapshots exactly as before. Only its starting value differs.
  - `game-data.json` → `player.coop_bleed_out_time: 30.0` added next to `player.bleed_out_time: 20.0`.
  - Server-side balance only (no wire effect): co-op enemy count, alive cap and health scaling lowered; at most 3 infected attack one player at once in co-op; Cumulus summons pause while the horde is above half the alive cap, and in co-op the regular final-wave horde stops at half once Cumulus is up; boss-part hits on client shots are lag-compensated; the wave-2 Gutter ambush is smaller for squads.
- **Client action:**
  - **Thin:** If you draw a bleed-out ring as `bleed / 20`, divide by 30 when more than one player is in the run (or by the first `bleed` value you saw after going `downed`).
  - **Full:** Same as Thin. Read `player.coop_bleed_out_time` from the regenerated `game-data.json` instead of hard-coding 30.
- **Docs updated:** `spec-thin.md`, `client-responsibilities.md`, `game-data.json`

## 2026-11-25 — Tolerate slow and blocked clients ([PR #2](https://github.com/kickofline/fallout-forecast/pull/2))

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `19`
- **Tiers affected:** Common, Thin, Full
- **Breaking:** No
- **Changes:**
  - Open Protocol WebSockets send a Ping every 20 s and allow 20 s for the matching Pong. Both intervals were 2 s.
  - Thin automatically sends the first `snap` in `run`, then sends at up to 2 Hz until optional JSON `{"t":"loaded"}`, first valid `in`, or 15 s from `load`. `loaded` can arrive during `loading` or `run` for either encoding.
  - Thin skips snapshot sends while its outbound transport queue is busy and samples fresh state when it drains. Pending events still batch within the 256-event cap. Draft and results messages stay ordered. The 524,288-byte reliable buffer cap stays in force.
  - Server logs now include Open Protocol disconnect reasons and available WebSocket close codes. Server-initiated closes can send an `error` or WebSocket close reason. This includes framing and buffer errors, the 5 s hello and 10 s Full join deadlines, and game-level rejection. A missed WebSocket Pong can still surface as an abnormal close.
- **Client action:**
  - **Thin:** Existing clients can keep waiting for the first snapshot. Optionally send `loaded` when ready, or send valid input after `status run` to enable the negotiated rate. Request a sustainable rate and accept gaps in snapshots. Display a diagnostic if delivered and handle EOF or WebSocket close.
  - **Full:** Keep answering WebSocket control Pings and game RTT probes. Treat a server-initiated disconnect as terminal, displaying any available error or close reason. RPC envelopes and catalog are unchanged.
- **Docs updated:** `spec-common.md`, `spec-thin.md`, `spec-full.md`, `KNOWN_ISSUES.md`, `conformance.md`, `AGENTS.md`


## 2026-11-25 — CIDR support for `FALLOUT_TRUSTED_PROXIES` (`d7c89ff`)

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `19`
- **Tiers affected:** Server config (Common listener)
- **Breaking:** No
- **Changes:**
  - `FALLOUT_TRUSTED_PROXIES` / `--trusted-proxies=` now accepts IPv4 and IPv6 CIDR subnets (e.g. `10.0.2.0/24`, `fd7a:115c:a1e0::/48`) in addition to exact IP addresses, with IPv4-mapped IPv6 (`::ffff:x.x.x.x`) normalization. Invalid entries are logged and ignored.
- **Client action:**
  - **Thin:** None.
  - **Full:** None.
- **Docs updated:** `server/README.md`

## 2026-11-25 — Listener hardening, callsign sanitization, and strict JSON output (`27dbfbf`, PR #1)

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `19`
- **Tiers affected:** Common, Thin, Full, Native
- **Breaking:** No (stricter validation and new rate-limit error string)
- **Changes:**
  - **Callsigns & chat (`game/net.gd`, `game/thin_server.gd`):** Native, Thin, and Full joins plus `Net._request_name` and chat now share `Net._clean_text` / `Net.clean_name` — stripping C0 (`< 0x20`), C1 (`0x7F–0x9F`), and bidi override/isolate code points (`U+202A–202E`, `U+2066–2069`), replacing `[`/`]` with `(`/`)`, and trimming Full `Net._hello` names to 32 chars (18 chars for Thin and `_request_name`; empty falls back to `"PLAYER"` / `"THIN PLAYER"`).
  - **RFC 8259 JSON backstop (`game/open_protocol_wire.gd`):** All server JSON frames pass through `OpenProtocolWire.strict_json`, escaping raw `0x00–0x1F` and rewriting Godot's non-standard `\v` to `\u000b`.
  - **Join-code rate limiting (`game/thin_server.gd`):** Constant-time join-code comparison; 5 wrong codes per address in 60 s triggers an exponential cooldown (`60 s` doubling up to `1 h`), plus a `30/min` server-wide cap. New terminal error message: `Too many join attempts, try again later`. Blocked addresses may also be dropped silently at TCP accept.
  - **Split connection pools (`game/thin_server.gd`):** Pre-`hello` sockets now have their own pool (`16` total, `3` per address) separate from the `12` established Thin + Full connections; `FALLOUT_TRUSTED_PROXIES` / `--trusted-proxies=` exempts reverse-proxy addresses from per-address limits.
  - **Full JSON input validation (`game/open_protocol/full_peer.gd`, `variant_json.gd`):** JSON `rpc`/`raw` frames require integer `ch` in `0..255` and boolean `rel` (invalid types fall back to defaults instead of casting); `VariantJson.from_json` caps nesting depth at `32` (deeper values decode as `null`).
- **Client action:**
  - **Thin:** Handle the new terminal `error` string `"Too many join attempts, try again later"` (and silent TCP close on rate-limit cooldown) cleanly in UI/reconnect logic.
  - **Full:** Same rate-limit handling; ensure outgoing JSON `rpc`/`raw` frames send integer `ch` (`0..255`) and boolean `rel` (not strings/numbers), and keep Variant payloads within depth `32`.
- **Docs updated:** `spec-common.md`, `spec-full.md`, `KNOWN_ISSUES.md`, `server/README.md`, `server/docker-compose.yml`

## 2026-11-25 — Open Protocol v1 launch: Thin + Full tiers (`ba4ea9a`, `947efeb`)

- **Versions:** Open Protocol `v1` · `Net.PROTOCOL` `19`
- **Tiers affected:** Common, Thin, Full
- **Breaking:** N/A (initial release; native Godot clients unchanged at `Net.PROTOCOL = 19`)
- **Changes:**
  - Added dedicated-server Open Protocol listeners on WebSocket `7780` and 4-byte LE length-prefixed raw TCP `7781` with JSON and binary encodings.
  - **Thin tier:** Server-simulated player slots (`hello`, `welcome`, `status`, `lobby`, `load`, `snap`, `ev`, `in`, `choice`, `draft`, `draft_done`, `tape`, `results`, `map_req`/`map`, `ping`/`pong`, `leave`, `error`).
  - **Full tier:** `MultiplayerPeerExtension` adapter (`FullPeer`) translating all 102 `SceneMultiplayer` RPCs and raw packets to JSON/binary Variant frames, with a 12-connection cap shared with Thin and a `10 s` post-`welcome` deadline to complete `Net._hello`.
  - Added full implementer docs, generated `open-protocol-schema.json`, `game-data.json`, `level-markers.json`, captured JSON/binary transcripts, and Python conformance checkers (`tools/thin_client/fake_client.py`, `tools/open_protocol/full_client.py`).
- **Client action:**
  - **Thin / Full:** Implement from `docs/open-protocol/AGENTS.md` baseline.
- **Docs updated:** Full `docs/open-protocol/` suite.
