# Fallout Forecast — Game Design Doc

Nov 19, 2026 · @Drew

> Snapshot of the live design doc: https://claude.ai/artifact/NwyXaaPmhz2YVwNuYezedt. The live doc is the source of truth.

## Overview

Fallout Forecast is a 1–4 player co-op first-person shooter in Godot 4.7, set in a quarantined 1987 suburb where a plague falls with the rain. Players are hazmat exterminators who clear five waves on one map, survive each storm's downpour by sharing cover, and gamble on gear from mystery crates.

| Jam theme | How the game meets it |
| --- | --- |
| Plague | The infection spreads through rain; infected enemies, mutations, downed players turn into enemies |
| 80's Baby! | Low-res PS1-era rendering, VHS overlay, neon suburb, synthwave, cheesy public-service announcements |
| Take a Chance on Me | Mutation Roll slot reel each wave and weighted loot crates with cursed weapons |
| I Wish it Would Rain | A storm cycle drives every system: enemy strength, visibility, suit integrity, music, where you can stand |

**Pillars**

- **The rain is the enemy.** Weather is not decoration; every storm phase changes how you must play.
- **Every roll is visible.** When chance decides something, the player sees it happen (reels, crate openings).
- **Stick together.** Shelter, decon and revives are shared, so splitting up is a choice with a cost.
- **Cheesy, not grim.** The tone is a late-night VHS horror tape: scary, but funny.

**Scope target:** one map, 3 enemy types plus a boss, 4 base weapons plus 3 cursed weapons, 5 waves, a run of about 20 minutes.

## Core loop

Each wave is one storm, about 3–4 minutes long; a run is five waves, and the fifth storm brings the boss.

1. **Calm (30 s).** Clear sky. Crates spawn, players loot, refill decon at showers, and pick a spot near cover.
2. **Mutation Roll.** Every player pulls a lever on the slot reel; the result changes this wave's enemies.
3. **Drizzle (60 s).** Infected arrive. Light fog, suit integrity drops slowly. Players push out to thin the horde.
4. **Downpour (60–90 s).** Enemies get faster and stronger, fog closes in, suit integrity drops fast. Fight from shelter or under a Shield Dome; lightning reveals enemies.
5. **Clearing (15 s).** Rain stops, downed players who were Turned respawn, score tally, and a cheesy PSA plays before the next Calm.

**Win:** survive wave 5 and break the boss's storm. **Lose:** every player is downed or Turned at the same moment.

## Weather system

One value, `storm_intensity` (0–1), owned by the host, drives enemies, visibility, suit integrity, particles and music. Starting numbers below are for tuning, not final.

| State | storm\_intensity | Fog | Enemy buff | Suit integrity loss (per s, exposed) | Special |
| --- | --- | --- | --- | --- | --- |
| Clear | 0.0 | none | none | 0 | crates spawn, showers refill 1 charge |
| Drizzle | 0.3 | light | none | 1 | puddles form; Gutters can spawn |
| Downpour | 0.7 | heavy | +30% speed and damage | 4 | lightning every 8–15 s |
| Acid Storm (wave 5) | 1.0 | heavy, green | enraged, +50% | 6 | the boss heals while it rains on it |

**Suit integrity** is a second bar (100) above health. While a player is exposed it drains at the rate above; at 0, health drains instead at the same rate. Decon showers restore it to 100 and spend one shared charge.

**Shelter.** A player is sheltered when an upward raycast from their head hits a roof, when they stand inside a Shelter area (garage, carport, bus stop, awning), or when they are inside a Shield Dome or under an Umbrella Stand. Sheltered players lose no suit integrity.

**Lightning.** During Downpour and Acid Storm a strike flashes the sky, outlines every enemy within 40 m for 2 s, and glitches the VHS overlay. Thunder plays 0.5–2 s later.

**Puddles.** Puddles grow during rain. Gutters spawn from them and from storm drains; standing in one drains the suit even under a roof.

## Chance systems

Two systems carry the chance theme, and the host makes every roll so all players see the same result.

**Mutation Roll (once per wave).** Each player pulls a lever on a three-reel slot machine shown on the HUD. The majority symbol becomes the wave's mutation. Three matching symbols is a jackpot: two mutations stack, and the team votes to cancel one of them.

| Mutation | Effect | Weight |
| --- | --- | --- |
| Spores | Enemies burst into a damage cloud on death | 25 |
| Armor | Enemies take half damage from the front | 20 |
| Swarm | Twice as many enemies at half health | 20 |
| Runners | Enemies move 40% faster | 20 |
| Splitters | Enemies split into two small ones on death | 15 |

**Mystery crates.** Crates spawn during Calm. Opening one plays a short spin, then rolls on the loot table.

| Result | Chance | Examples |
| --- | --- | --- |
| Common | 70% | ammo, med kit, suit patch, base weapon |
| Rare | 25% | Flare Gun, extra decon charge |
| Cursed | 5% | Leaky Nailgun, Boombox Launcher, Lucky Penny Revolver |

The **Double-or-nothing crate** (one per wave from wave 2) needs two players to open it together: 50% two rares, 50% one cursed weapon forced on a random player.

## Co-op design

The game supports 1–4 players, and shared resources give the team a reason to stay together.

- **Downed, then Turned.** At 0 health a player is downed. Teammates have 20 s to revive them (hold interact for 3 s), and rain cuts that timer in half. If nobody revives them, the player is Turned: they control a Drip for the rest of the wave, can attack their old team, and respawn at Clearing.
- **Shared decon.** All showers draw from one team pool of charges, so the team decides who gets cleaned.
- **Group Mutation Roll.** Every player pulls a lever, and the team votes to cancel one mutation on a jackpot (see Chance systems).
- **Double-or-nothing crate.** It needs two players to open, and a cursed result lands on one random player.
- **Shared cursed effects.** Some cursed weapons affect the whole team; the Boombox Launcher draws enemies to everyone nearby.
- **Ping wheel.** Tap Z, middle mouse or D-pad Down to mark what you are looking at. If downed, tap to ask for a revive. Hold to open the radial menu, aim with the mouse or right stick, and release to send. Aim at the center to cancel. Team markers show the sender's suit color, distance and an off-screen direction.

**Scaling by player count** (retuned 2026-12-01 after the 3–4 player cloud playtest)

| Players | Enemy count | Alive cap | Enemy health | Decon charges | Crates per Calm |
| --- | --- | --- | --- | --- | --- |
| 1 | ×1.0 | ×1.0 | ×1.0 | 4 | 3 |
| 2 | ×1.4 | ×1.2 | ×1.05 | 5 | 4 |
| 3 | ×1.75 | ×1.4 | ×1.1 | 6 | 5 |
| 4 | ×2.1 | ×1.6 | ×1.15 | 7 | 6 |

In solo play, a downed player gets one self-revive per wave, and Turned is replaced by a respawn at Clearing with half suit integrity.

Co-op pressure limits: at most three infected attack one player at once (the rest hold at range), a downed player has 30 s to be revived (20 s solo, both halved in rain), each spawn group grows by one infected per extra player, and the wave-2 Gutter ambush grows by one Gutter per extra pair of players. Cumulus skips a summon while more than half the alive cap is up, and in co-op the regular final-wave horde stops at half its size once Cumulus arrives.

## Enemies, boss and weapons

The content list is small on purpose: 3 enemies, 1 boss, 4 base weapons and 3 cursed weapons. Numbers are starting values for tuning.

**Enemies**

| Enemy | Role | Health | Behavior | Appears |
| --- | --- | --- | --- | --- |
| Drip | Basic melee | 60 | Shambles toward the nearest exposed player first | All phases |
| Gutter | Ambusher | 40 | Crawls out of drains and puddles, lunges at legs | Drizzle and later |
| Mister | Ranged | 80 | Lobs spore arcs that leave a short damage cloud; keeps its distance | Wave 2 and later |

**Boss: Cumulus (wave 5).** A bloated spore cloud that floats over the cul-de-sac and makes its own Acid Storm. It has 3 glowing sacs; each sac destroyed lowers `storm_intensity` by one step and drops the boss lower. Once all three are gone, its core is exposed and keeps about 15 m of horizontal distance. It attacks roughly every two seconds, cycling between an acid downburst, a staggered crosswind volley, and a squall that leads a moving player. Landing rings mark the impacts. It heals while rain falls on it, so the Flare Gun's fog-burn and Shield Dome pushes matter.

**Base weapons**

| Weapon | Role | Notes |
| --- | --- | --- |
| Pump Shotgun | Starter, close range | 6 shells, strong knockback |
| Spray Rifle | Crowd control | Fast fire, low damage, good on Swarm waves |
| Flare Gun | Utility | Burns away fog in a 10 m radius for 8 s and marks enemies |
| Bug Bomb | Grenade | Area damage, clears puddles |

**Cursed weapons (crate only)**

| Weapon | Upside | Downside |
| --- | --- | --- |
| Leaky Nailgun | Very high damage, pierces | Drains your suit even in shelter |
| Boombox Launcher | Rockets with large blast | Each shot pulls nearby enemies toward the shooter and teammates |
| Lucky Penny Revolver | 25% chance per shot of a one-hit kill | 10% chance per shot of jamming for 2 s |

## Level design: downtown Pinecrest

The game takes place in one quarantined slice of town, 130 × 130 m: a Main Street downtown with suburbs behind it. Every zone has a shelter within about 8 seconds' run, and open ground (where crates spawn) sits between them.

- **Main Street** runs east–west through the middle: road, sidewalks, two bus stops, wrecked cars for cover, storm drains, sodium streetlights (two flicker) and a working traffic light at the Pinecrest Lane corner that blinks amber in the Acid Storm. Both ends are quarantined with police cars (flashing light bars), barriers and QUARANTINE ZONE signs; enemies pour in from there.
- **Downtown storefronts** line the south side in two blocks with an alley between: Video Vault, Arcade, Laundromat, Diner, Pharmacy, Hardware, each with a flickering neon sign. A long awning over each block is the main shelter strip.
- **Pinecrest Plaza rooftop deck** sits behind the east block, reached by a ramp from the parking lot: exposed high ground that looks over Main Street.
- **Parking lot** behind the shops: parked cars and dumpsters for cover, puddles that grow fast, light poles.
- **Town square** at the west end: a gazebo (shelter), a fountain, benches and trees.
- **Gas station** at the east end: a big canopy (the largest shelter), pumps, a kiosk, a tow truck and a police car.
- **Pinecrest Lane and the cul-de-sac** to the north: ten houses in all along the lane, the circle and Main Street, with garages, carports and porches as shelters, porch pumpkins (it is Oct 31, 1987), and the dead oak in a raised planter at the center. An abandoned ambulance sits in the lane.
- **Pinecrest Park** in the northwest: the PINECREST water tower (visible from everywhere), a picnic pavilion (shelter), a playground and trees.
- **Decon showers:** three, in the west garage, at the laundromat and under the gas canopy.
- **Spawns:** 8 enemy spawns around the edges (both Main St ends, the back fences, the lot, behind the gas station), 7 storm drains plus 15 puddles for Gutters, 12 crate spots, 4 player spawns under the Block B awning on Main Street (every district starts the squad under cover), and the boss anchor over the Main St intersection.

Build order: graybox first, then dress with Kenney City Kit models. Collision boxes are fitted to each model, and the shelters stay simple shapes so their areas are exact.

## Art and audio direction

The game should look like a horror movie taped off late-night TV in 1987: low resolution, wobbly geometry, neon in the dark, green rain.

**Rendering**

- Render the 3D world in a `SubViewport` at 320 × 240 with nearest-neighbor scaling to the window.
- Vertex snapping in the material shader for PS1-style wobble; affine texture warping as an option.
- A screen shader with an ordered dither, slight color bleed, scanlines and a vignette.
- A VHS overlay: "REC ▶" and a timestamp counting from OCT 31 1987 11:47 PM, tracking lines that glitch on lightning strikes and when a player is downed.
- Low-poly models with 64–128 px textures. All models come from Kenney and Quaternius low-poly asset packs; the retro shader ties their styles together.

**Palette**

- Neon pink and teal on storefronts and the arcade sign.
- Sodium-orange streetlights.
- Sickly green for plague rain, spores and the boss.
- Deep navy night sky, which turns green during the Acid Storm.

**As built (textures):** every Kenney model shares one 80s palette: cream and salmon siding, mint, powder blue, mustard, avocado, wood-panel browns, navy and charcoal, with neon pink, cyan and purple accents. It works by remapping each kit's colormap. Map surfaces are 64 × 64 pixel-art textures with nearest filtering: speckled asphalt, slab sidewalks, dithered lawn, brick pavers, lap siding, teal shingles, wood planks, diamond plate, pink and cyan striped awnings, and a red-and-cream gas canopy. The sky is a synthwave dusk (navy to magenta-orange) under a low orange sun, with warm mauve ambient light.

**Audio**

- An original synthwave theme begins on the title screen and continues through the lobby and gameplay. A bass pulse, percussion, and a boss arrangement react to storm intensity, enemy pressure, low health, and boss encounters.
- A gated-reverb drum hit as each Downpour begins.
- Rain and wind rise with the storm. Shelter filters the rain and softens the wind.
- Synthesized radio cues announce the storm countdown, arrival and clearing. Spatial sounds telegraph infected attacks and signal decon spray and shield dome deployment or collapse.
- The score and some effects come from royalty-free asset packs. Original effects and their generators are credited in `assets/audio/CREDITS.md`.
- PSAs voiced by a team member doing a cheesy anchor voice, then bit-crushed.

## UI and game flow

Screens run in a straight line: Title, Lobby, Run (5 waves with a PSA between each), then the Results screen and back to the Lobby.

1. **Title:** a skippable cassette insert with mechanical audio and a tracking transition into the VCR playback menu. Use **Suit** to customize the survivor for solo play.
2. **Lobby:** up to four players can choose one of eight suit colors and five hazmat skins in a rotating 3D preview. The lobby syncs the selected look and assigns a free color if two players pick the same one. Players join through the LAN list, a direct address or the cloud server, then ready up.
3. **Run HUD:**
   - Bottom left: health and suit integrity bars, plus an EXPOSED warning that flashes in rain.
   - Bottom right: weapon, ammo, and a cursed-weapon icon when one is held.
   - Top center: storm state, wave number and phase timer.
   - Left edge: teammate cards with name, health, suit and downed or Turned state.
   - Center: the slot reel during the Mutation Roll, and crate spin results.
4. **PSA screen (between waves):** a 10 s fake public-service announcement with a tip, such as "Stay dry, stay alive. Pinecrest Health Dept.", over the score tally.
5. **Results:** waves survived, kills, revives, times Turned, best cursed weapon roll.

The UI uses one chunky pixel font, styled like a hazmat suit's display.

## Technical design (Godot 4.7)

The host is the server and decides everything that matters; each client controls only its own movement and aim. Build networking from day one, not after single-player works.

**Autoloads**

| Autoload | Job |
| --- | --- |
| `Net` | Host or join with `ENetMultiplayerPeer` (port 7777), the lobby roster, LAN discovery on port 7778, disconnect handling, and the one `is_host()` / `is_online()` the rest of the code asks |
| `GameManager` | Wave and phase timers, enemy scaling by player count, win and lose checks |
| `WeatherManager` | Weather state machine and `storm_intensity`; emits `storm_changed`; host only, synced to clients |
| `RNG` | Weighted rolls from table resources; host only, results sent to clients by RPC |

**Resources:** `LootTable.tres`, `MutationTable.tres`, `WeaponData.tres` (one per weapon), `EnemyData.tres` (one per enemy).

**Scenes:** `Title`, `Lobby`, `Level_Pinecrest`, `Player`, `Enemy_Base` with `Drip`, `Gutter`, `Mister`, `Boss_Cumulus` inherited from it, `Crate`, `DoubleCrate`, `DeconShower`, `Shelter` (an `Area3D`), `SlotReelUI`, `HUD`, `RetroScreen` (the SubViewport and shader).

**Who has authority**

| Thing | Owner | How it syncs (as built) |
| --- | --- | --- |
| Player movement and aim | That player's client (`set_multiplayer_authority`) | Manual RPC: the owner sends its transform to the host at 20 Hz and the host relays it to the other clients |
| Player health, suit and state | Host | One RPC per player every 0.2 s with health, suit, state and bleed timer |
| Shooting and damage | Host | Client plays effects at once and sends `request_shot(weapon path, origin, dir, seed)`; the host validates, raycasts and applies damage, then relays the effects |
| Enemies and AI | Host | Reliable spawn and despawn by net id, one unreliable packet per tick with every enemy's position and yaw; `NavigationAgent3D` runs on the host only |
| Crates, loot and mutations | Host | Crates spawn by unique name so paths match; the host rolls, owns the reels and the vote tally, and every client plays the same landing |
| Boss | Host | Reliable spawn and death; position, part health and burn at 10 Hz |
| Weather | Host | Phase changes by RPC; each client eases `storm_intensity` locally. The boss's sacs send an intensity override |
| Lightning | Host | One RPC with position and a seed so flash, outlines and thunder line up |
| Suit integrity | Host | Each client reports its exposed state; host does the math |
| Downed, revive, Turned | Host | Host flips the state; a Turned player gets authority over their Drip |

**Why manual RPC instead of MultiplayerSynchronizer and MultiplayerSpawner:** the whole project already talks in `@rpc` (weather, shots, effects, decon), the node paths are deterministic, and a hand-written `SceneReplicationConfig` per node is one more thing to get wrong without an editor open. So player transforms, vitals and enemies each have a small `_push_*` / `_apply_*` pair instead. Revisit if the sync code starts growing.

ENet is client/server: **clients cannot address each other.** Every "broadcast" is therefore client → host → clients, and the host relays. That is why the player RPCs are `any_peer` with an explicit sender check rather than `authority` — a player node's authority is its owner, so an authority-checked RPC on it would reject the host relaying on a client's behalf.

**Notes**

- Trust the client's aim and let the host check only that the shot is possible. Don't build lag compensation.
- Test with several instances using Debug, Customize Run Instances (2–4 instances) on every feature.
- Both developers use the latest stable Godot 4.7 release (4.7.2 at time of writing) and update together.
- Direct IP or LAN for the class demo. GodotSteam lobbies are a stretch goal.
- Keep `RetroScreen` local to each client; it never touches the network.

## As built

Drew's week 1 and week 2 tasks are done and pushed to `master` (as of Nov 19, 2026). The game starts fullscreen (F11 toggles) and plays solo from the title screen, or 1–4 player co-op over the LAN or a typed IP. Graybox numbers below are starting values for tuning.

| Piece | Where | What it does now | Hook for the rest of the game |
| --- | --- | --- | --- |
| Pinecrest graybox | `levels/pinecrest/level_pinecrest.tscn` | 130 × 130 m downtown map, as in Level design, built from Kenney City Kit, Car Kit, Graveyard Kit and Roads models (CC0, assets/kenney/) with box collision fitted to each model. Shelters (awnings, gazebo, gas canopy, pavilion, bus stops, garages, carports, porches) are CSG with exact Area3Ds. Dynamic props: props/flicker.gd (neon and streetlight flicker), props/traffic\_light.gd, props/police\_lights.gd. Characters: hazmat-yellow worker for the player, Kenney zombie (Drip), prone zombie (Gutter), green ghost (Mister), styled by props/model\_style.gd. Baked `NavigationRegion3D` | Points are found by group: `player_spawn` (4), `enemy_spawn` (5), `drain_spawn` (4), `crate_spawn` (6), `decon_shower` (2), `boss_anchor`; shelters are `Area3D`s in group `shelter` on physics layer 4. Rebake the navmesh in the editor after moving geometry |
| Player | `player/player.tscn`, `player.gd` (`Player`) | Walk 5, sprint 8, crouch 2.5 m/s, jump \~1.2 m, mouse and gamepad look | Input and physics run only when `is_multiplayer_authority()`; local player is in group `local_player`, all in `players`. `sheltered` + `sheltered_changed` (roof raycast or shelter area), in\_puddle (feet in a puddle area on physics layer 5), and exposed = not sheltered or in a puddle. The owning client sends sheltered and in\_puddle to the host by RPC whenever they change; the host reads exposed for suit integrity and Drip targeting. A Shield Dome only needs an Area3D on layer 4 to count as shelter |
| WeatherManager | autoload, `weather/weather_manager.gd` | Runs Calm 30 s → Mutation Roll 5 s (placeholder) → Drizzle 60 s → Downpour 60–90 s → Clearing 15 s, five waves; Downpour on wave 5 is the Acid Storm | Host runs timers and sends phase changes by RPC; clients ease `storm_intensity` locally. `enemy_buff()`, `suit_loss_per_second()`, `is_raining()`, signals `phase_changed`, `storm_changed`. GameManager can set `auto_cycle = false` and call `set_phase()`; call `sync_to_peer(id)` when someone joins |
| Weather visuals | `weather/weather_fx.gd` (node `WeatherFX` in main) | Rain that follows the camera and stops on roofs, fog, darker sky and sun; green rain and fog in the Acid Storm | Local only, never networked |
| Puddles | weather/puddle.gd, 8 puddles under Puddles in the level | Grow while it rains (full size after 45 s of full-intensity rain, radius 1.6 to 2.8 m) and dry in 25 s once it stops; green in the Acid Storm. A player whose feet are in one is exposed even under a roof. Gutters can crawl out once a puddle is half grown | Area3D on physics layer 5, group puddles. clear() dries one instantly (Bug Bomb). Growth follows storm\_intensity on each client, so nothing is networked. Puddle visuals are built at runtime, so they don't show in the editor |
| Lightning | WeatherManager (timing), weather/lightning\_fx.gd (node LightningFX under WeatherFX) | During Downpour and the Acid Storm a strike lands every 8–15 s at a random spot. Each client flashes the sky, draws a jagged bolt (same shape everywhere from the seed), lights up every enemy within 40 m of its camera as a glowing silhouette through walls and fog for 2 s, and plays thunder 0.5–2 s later, quieter with distance. Thunder is synthesized at startup at -10 dB; drop a recorded clip into thunder\_stream to replace it | Host calls strike\_lightning(); one RPC carries position and seed; signal lightning\_struck(position, seed) for RetroScreen's VHS glitch later. EnemyBase.reveal(seconds) is reusable for the Flare Gun. F6 strikes now |
| HUD | ui/hud.tscn + hud.gd, ui/teammate\_card.tscn (node HUD in main) | Bottom left: suit and health bars, EXPOSED flashing while exposed in rain. Top center: storm state (colored) and WAVE n / 5 · PHASE · m:ss. Left edge: a card per teammate with name, health, suit and DOWNED or TURNED. Bottom right: weapon and ammo, hidden until the player has them. Crosshair. Plain default font until the week 3 restyle. The old debug text stays; F9 hides it | Reads plain properties off each Player and falls back when missing: health, max\_health, suit\_integrity, display\_name, state ("ok", "downed", "turned"), weapon\_name, ammo, max\_ammo. Sam: add those to the player and the HUD picks them up |
| Weapons | weapons/: weapon\_data.gd (WeaponData), weapon\_holder.gd (node Player/Head/Camera3D/WeaponHolder), projectile.gd, shot\_fx.gd, one .tres per weapon | Pump Shotgun (8 pellets × 12, 6 shells, strong knockback), Spray Rifle (auto, 9 dmg, 40 rounds), Flare Gun (a flare that sticks, burns 8 s and reveals enemies within 10 m; 25 on a direct hit), Bug Bomb (bouncing, 1.6 s fuse, 75 dmg in 5 m, clears puddles). Kenney Blaster Kit models in first person with bob, recoil and a reload dip; tracers, muzzle flash, impact puffs, red hit flash on enemies. LMB fire, R reload, 1–4 or wheel to switch (pad: RT, X, LB/RB). No gun sounds yet. Player now has 100 health; at 0 a placeholder DOWNED state gets them back up after 5 s at half health | The client plays effects at once and sends request\_shot(weapon, origin, dir, seed) to the host; the host checks the origin is within 4 m of that player's head, raycasts with the same seed and applies damage, then sends the effects to the other peers. Flares and bombs are simulated on every peer and only the host's copy deals damage. Cursed weapons can be new WeaponData .tres files. Sam's downed/revive/Turned replaces the placeholder in Player.take\_damage |
| RetroScreen | retro/retro\_screen.tscn + .gd, retro\_screen.gdshader, ps1.gdshader (node RetroScreen in main, under the HUD) | Screen post effect on the 3D view: 240-line pixelation (width follows the aspect), colour bleed, 4×4 ordered dither to 32 levels, scanlines, vignette, constant tape jitter. VHS overlay: blinking ● REC ▶ and a timestamp counting from OCT 31 1987 11:47 PM. Tracking glitch (sliding bands, rolling bar, snow) on every lightning strike and while the local player is downed. Every opaque material is swapped at runtime for a PS1 shader with vertex snapping and nearest filtering, including enemies and guns spawned later. F8 toggles it all. The HUD stays sharp | Local only, never networked. Done as a screen-texture shader instead of a 320×240 SubViewport, so no scene had to move into a viewport; the look is the same. Transparent, unshaded and emissive materials (rain, puddles, signs, lights) are left alone. Affine texture warping is in ps1.gdshader as an off-by-default option |
| Enemy\_Base, Drip, Gutter, Mister | `enemies/enemy_base.tscn` + `.gd` (`EnemyBase`), `enemies/drip/` | Drip (60 HP, 2.5 m/s, 10 dmg melee) chases the nearest exposed player first, then anyone; follows a `NavigationAgent3D` path. Gutter (40 HP, 3.5 m/s, 12 dmg) crawls out of storm drains and grown puddles and lunges at 11 m/s from 6 m. Mister (80 HP, 2 m/s) holds 12 m away, backs off inside 7 m, and every 3 s lobs a spore arc that leaves a 2.5 m cloud doing 6 dmg/s for 4 s | AI runs on the host only. `take_damage(amount, source)` for shooting; `died`, `damaged`, `attacked` signals. Melee calls `take_damage` on the player if it exists. Tuning lives in `EnemyData` resources (`drip_data.tres`) |
| Placeholder spawner | `enemies/enemy_spawner.gd` (node `Enemies` in main) | Spawns Drips at `enemy_spawn` markers during Drizzle and Downpour, up to 12 alive, picked by weight: Drip 6, Gutter 3 (from drains or puddles), Mister 2 (wave 2 and later) | Children get readable names, so a `MultiplayerSpawner` can point at `Enemies`; replace with GameManager's waves |

Physics layers: 1 world, 2 player, 3 enemy, 4 shelter. Debug keys (debug builds, host): F1 next phase, F2 jump to wave 5, F3, F4, F5 spawn a Drip, Gutter, Mister. Enemies follow the agent's path themselves and repath every 1.5 s. The center island is now a 0.5 m planter so enemies path around it. Mister spores and clouds are plain script nodes under Enemies; replicating them needs a spawn function on the MultiplayerSpawner.

Done in week 2: remote players report their exposure to the host (see Player above), so the host no longer needs a synced `sheltered` on the player's `MultiplayerSynchronizer` for it. Sam's suit-integrity math reads player.exposed × WeatherManager.suit\_loss\_per\_second().

### Networking and lobby (November 19, 2026)

The title screen has **PLAY SOLO**, **HOST GAME** and **JOIN GAME**.

| Piece | Where | What it does now |
| --- | --- | --- |
| Session | `game/net.gd` (autoload `Net`) | `ENetMultiplayerPeer` host on port 7777, up to 4 players. `is_host()` means "no peer, or we are the server", so offline is the host of a game of one and solo runs the same code path as a hosted game. `is_online()` guards every RPC that needs a peer |
| Lobby | `ui/lobby.tscn` + `ui/lobby.gd` | Roster with ready flags (kept by the host, pushed by RPC), START RUN on the host, LEAVE. The host shows its LAN address so the other player can type it in |
| Finding games | `ui/server_browser.tscn` + `ui/server_browser.gd` | The host answers UDP probes on port 7778; the join screen broadcasts to `255.255.255.255` **and** `127.0.0.1` (so two windows on one machine find each other) once a second and lists whatever answers with name, players and IP. A manual address box covers blocked discovery. Servers not seen for 3 s drop off |
| Player nodes | `main.gd` | Solo keeps the Player baked into `main.tscn`. In a session every peer builds the same set from the roster: `Players/P_<peer id>`, authority set before `add_child`, spawn point by roster index so a newcomer never moves anyone |
| Late joiners | `Net._hello`, `GameManager._on_peer_joined` | Sent into the run scene, then handed the phase, the decon pool and the active mutations |
| Disconnects | `main.gd`, `ui/pause_menu.gd` | A client leaving is removed from the roster and its player node; losing the host returns everyone to the title instead of leaving them in a dead run |

What still crosses the network only as visuals: rain, fog, puddles, the retro shader, music and the HUD all run locally.

Remote players and infected interpolate host-relayed movement (15 Hz for infected, 20 Hz for players). Infected windup, molt, death audio, death fragments, and decon spray play on every peer. Host-side lag compensation rewinds enemy and Turned-player capsules analytically against static world cover using per-peer smoothed RTT (`PROTOCOL = 4`).

**November 20 update.** The build now has custom art throughout, a dedicated cloud server, a browser build, and fixes for every finding from the November 19 playtest and whole-game review.

| Area | What was built | Where |
| --- | --- | --- |
| Guns | Code-built firearms replace the Kenney blasters: carbine with a reflex red dot, pump shotgun with a brass bead and animated forend, custom cursed weapons. ADS aligns the sight to screen centre and hides the crosshair. | `weapons/gun_models.gd`, `weapons/weapon_holder.gd` |
| Gun audio | Synthesized gunshots (crack, body, thump, slapback echo), flesh impacts, pump and mag-swap sounds. Buses with a limiter and music ducking. | `tools/audio/gen_gun_sfx.py`, `game/sound.gd` |
| Grenades | Flare Gun became the Shield Dome (thrown, full shelter inside, pushes infected out). Bug Bomb became a Frag Grenade. Both show a throw-arc preview with a landing ring. | `weapons/projectile.gd`, `weapons/*.tres` |
| Infected | Jointed limbs, reaching arms, hanging jaws, varied outfits, archetype gaits, hit reactions, growls, windup tells, and client-replicated directional death fragments. | `enemies/infected_model.gd`, `enemies/enemy_base.gd`, `enemies/enemy_spawner.gd` |
| Players | Animated hazmat model (walk, sprint, aim, downed, Turned), with a synced color and skin picker and a saved solo preference. Remote players are interpolated. | `player/player_model.gd`, `ui/suit_picker.gd` |
| Map | All 17 buildings individually modelled. Signs are modelled neon tubes mounted on facades or posts; none float. | `props/building_kit.gd`, `props/pinecrest_*.gd`, `props/neon_lettering.gd` |
| Pacing | Ready-up (H) skips Calm and Clearing. The first Calm has a storm countdown, and authored wave beats vary the infected attacks. | `game/game_manager.gd`, `enemies/enemy_spawner.gd` |
| Mutations | 11 enemy mutations (original 5 + Conductors, Molting, Undertow, Static Charge, Pressure Front, False Clearing) with 3D model tells, plus 11 persistent stacking **Player Bio-Mutations** rolled every wave (2 on a Jackpot) and shown on the HUD and SlotReelUI. | `game/mutation_table.tres`, `game/mutation_roll.gd`, `game/game_manager.gd`, `ui/slot_reel.gd`, `ui/hud.gd` |
| Multiplayer & lag comp | All transport is WebSocket (`PROTOCOL = 4`). Host measures per-peer RTT at 1 Hz and rewinds enemy/Turned-player hitboxes analytically (`LagComp`, capped at 250 ms and clipped by static world cover) for client hitscan shots. Clients run their own fire cooldown and ammo count, and the host paces their shots with fire credit that lets a shot land up to 0.2 s early, so jitter no longer drops shots. LAN discovery uses broadcast, per-interface broadcast and multicast. Global pause. Dedicated headless server at `wss://fallout.drew.place`. | `game/net.gd`, `game/lag_comp.gd`, `game/dedicated_server.gd`, `weapons/weapon_holder.gd`, `server/` |
| Web and deployment | Godot Web export runs in Compatibility mode at `https://drewdettmer.com/fallout/`. GitHub Actions verifies both Docker images and builds rolling desktop releases from `master`. | `web/`, `server/`, `.github/workflows/` |
| Team pings | Contextual tap and six-command wheel, with host-checked relay, suit-colored markers, distance and radio cues. Infected and revive markers follow their targets. | `game/ping_system.gd`, `ui/ping_hud.gd` |
| Title and sound | Cassette transport and VCR playback menu, gated Downpour drums, storm bulletins, shelter-responsive wind and spatial hazard cues. | `ui/title.gd`, `ui/vcr_deck.gd`, `game/sound.gd` |
| Fixes | Decon repair hold no longer resets near the shower; HUD vitals readable; lightning reveal is announced; solo play no longer errors after leaving a session; host skips closing WebSockets during disconnect broadcasts; `AmmoDrop` caches shared materials; Dev Menu labels match Shield Dome and Frag Grenade. | `player/player.gd`, `ui/hud.gd`, `game/net.gd`, `weapons/ammo_drop.gd`, `ui/dev_menu.gd` |

**November 20 night update.** The mutation roll became a draft, the UI moved to a VHS font, and the web build got a round of hitch fixes plus a built-in profiler.

| Area | What was built | Where |
| --- | --- | --- |
| Mutation draft | The forecast sets the enemy modifier and suggests useful responses. Players pick a player-mutation card with 1/2/3 or D-pad from a strip above the HUD. Solo resolves at once, and sessions tally one vote per peer. Active mutations are listed with descriptions on the pause screen. | `game/mutation_roll.gd`, `ui/slot_reel.gd`, `ui/pause_menu.gd` |
| Teammates | Nameplates with distance and health over teammates, drawn through walls; off-screen and behind-you pointers; REVIVE and TURNED states called out. | `ui/teammate_markers.gd` |
| Lobby and join | Force start for any player. CLOUD PLAY joins the dedicated cloud server or the SERVER (WSS) address in Settings. The server lobby votes on the map. 4:3 console layout. Protocol v15. | `ui/lobby.gd`, `game/net.gd`, `ui/title.gd` |
| Ending | Boss victory clears the remaining infected, broadcasts the lifted quarantine and bursts sparks over the street; defeat fades to SIGNAL LOST. Results add an epilogue, time on tape, squad mutations, an MVP and an end-of-tape sign-off. | `game/game_manager.gd`, `main.gd`, `ui/results.gd` |
| UI | VT323 (OFL) VHS font everywhere; default size 20. Loading-tape screen when entering a run. | `assets/fonts/`, `game/scene_loader.gd` |
| Audio | The original score runs continuously from title to run and crossfades its layers in response to combat and the storm. Web uses browser sample playback for score and thunder. Music dips when the delayed thunder actually plays. | `game/sound.gd`, `weather/lightning_fx.gd`, `tools/audio/gen_forecast_score.py` |
| Web performance | Fog stays enabled so the first rain no longer recompiles every shader; no dynamic gunshot lights on web; infected merged to one mesh per bone; low-poly torus/sphere defaults; lighter web neon; web-only static prop batching; a still title backdrop on web; small-asset preloading on menus; a shader warm-up behind a TUNING IN card. | `weather/weather_fx.gd`, `props/mesh_merge.gd`, `props/static_batcher.gd`, `game/warmup.gd`, `game/preload.gd` |
| Telemetry | Every client auto-sends anonymous session, perf (frame histogram, 100 ms+ spikes with the events before them) and run events to fallout-telemetry.drew.place; Settings > SEND TELEMETRY turns it off. Perf overlay stays in Settings; the pause-menu report export is gone. | `game/perf.gd` |
| Starter kits | Players begin with a blank inventory while choosing between Pump Shotgun, Nail Driver, or Service Revolver using 1/2/3 or D-pad Left/Up/Right. On selection, the host grants the chosen weapon, seeded reserve ammo, 2 Frag Grenades, and 1 Shield Dome. | `weapons/run_loot.gd`, `weapons/weapon_holder.gd`, `ui/starter_picker.gd` |
| Airdrops | Calm announces a drop. It lands early in Drizzle at a reachable outdoor site, aiming for a roughly 22 m crossing. The pallet remains through Downpour and yields an overclocked reward per player plus an ammo box per player. | `game/crate_manager.gd`, `crates/supply_station.gd` |
| Loot and slots | Five slots, tap to pick up or swap, and G or R3 to drop the selected item. Ground guns display their 3D models. Scrap stations show three priced offers. Buying adds the chosen item to a slot or stack and drops the displaced selected item if full. Stock rotates after purchase and each Calm. | `weapons/world_pickup.gd`, `ui/item_hotbar.gd`, `game/crate_manager.gd` |
| Tree cover | Solid trunks block shots. Leafy canopies give rain shelter in Pinecrest, Maple Hollow, and Harbor Point. | `props/tree_shelter.gd`, `levels/` |
| Harbor Point | A four-way Fish Exchange, walk-through Cannery, raised Signal Walk, and separate rescue and customs routes connect covered fallback spots. Quay ramps and solid pier skirts give players ways out of the tidal basin. The Dec 3 layout pass loops West Pier and Rescue Pier through an evacuation gangway, makes both crane bases walk-in shelters, adds waist-high jersey barriers and crate piles across the open aprons, closes the wall-to-wall lanes on the yard and waterfront roads, keeps puddles out of shelter mouths and ramp feet, and moves every enemy spawn and storm drain to hidden edge routes at least 12 m from any shelter. | `levels/harbor/level_harbor.tscn`, `tools/levels/build_harbor.gd` |
| Storm combat | Drips, Gutters and Misters anchor the waves. Armored Hailstones lead each Downpour from wave 2 and can recur in regular groups. Cloudburst is the sole named miniboss and joins the wave 3 Downpour. It alternates a three-impact acid rain front with a ring of four pools that leaves the eye and diagonal exits dry. Blackout adds Static, Swarm adds Sleet, Heavy Weather adds Thunderhead, and Flood swaps Gutters for Undertow. Smog can join Downpour from wave 4. Regular groups cap these specialists at two, with one of each type. Wave 2 keeps the Gutter airdrop ambush. Clearing retires up to three normal stragglers after a short cleanup window. | `enemies/wave_plan.gd`, `enemies/enemy_spawner.gd` |
| Spawn variety & anti-conga | Groups of 4+ split across two or three bearings around the squad. Each lane comes from a fair anchor (hidden from everyone, at least 12 m away, not right behind a player, with a navmesh route to the squad), avoids recently used anchors, scatters a few metres off its marker, and is rechecked as each infected appears. Gutters get their own drain lane, and the wave-2 ambush uses the two closest drains. On the host, every infected walks its own lateral lane, swings wide of corners, varies its stride (±6%) and turn response, and steps sideways from close neighbours. About 30% of melee infected in bigger packs detour via the squad's flank. Infected stuck on a lip hop out. No network changes. | `enemies/enemy_spawner.gd`, `enemies/enemy_base.gd` |
| Acid and refuge | Rain severity and suit drain rise together. The first exposure has one brief warning per storm, and puddles immediately override stationary shelter. A Shield Dome also protects downed players. The HUD distinguishes dry cover, rain and acid pools. | `player/player.gd`, `weather/weather_manager.gd`, `ui/hud.gd` |
| Preparation | Each forecast favors relevant player draft options. Starting kits and rotating Wave 1 cabinet stock cover every firearm, including cursed guns and the rare Disruptor. Cabinets also offer recovery and portable shelter. | `game/mutation_roll.gd`, `game/crate_manager.gd` |
| Shot feedback | The owning client plays a regular co-op gun's muzzle report, flash and recoil immediately. The host resolves ammo, hits, enemy reactions, tracers and surface contact. | `weapons/weapon_holder.gd`, `weapons/weapon_combat.gd` |
| Suits and feats | All 10 suit colours and 5 skins are available from the start. The host confirms 31 achievements (3 hidden), and each player saves their progress locally. Earned patches appear on the Patch Wall, in commendation toasts, and on the results screen. | game/feats.gd, game/feat\_tracker.gd, ui/feats\_screen.gd, ui/achievement\_toast.gd |
| HUD | AAA pass at 4:3: no black boxes, icon + thin-bar vitals, compass with red infected dots, wave diamonds, segmented boss bar, idle fade, key-cap prompts, bleed-out ring. Obvious text cut across HUD, popups, banners and menus. | ui/hud.gd, ui/broadcast\_ui.gd, ui/ping\_hud.gd |
| Enemy tuning | Shield Dome pushes enemies out and blocks acid and spores; same-kind clouds merge instead of stacking. Hailstones turn slowly. Cumulus tracks one player at a time, hovering near them until the core is exposed and then keeping its distance. | weapons/projectile.gd, enemies/mister/spore\_cloud.gd, enemies/boss/boss\_cumulus.gd |
| Maps and web | Maple Hollow is now a forest around the church and cemetery, with wind sway. Web folds materials to fewer shader variants and warms every one before the level shows; vertex shading on web. Web launch page has PLAY and DOWNLOAD (nightly builds). | retro/web\_materials.gd, game/warmup.gd, web/shell.html |

**November 23 gameplay update.**

| Area | What was built | Where |
| --- | --- | --- |
| Loadout and mutations | Players start empty-handed until selecting their opening weapon (`Pump Shotgun`, `Nail Driver`, or `Service Revolver`) in the Field Kit overlay, which then equips the weapon, its reserve ammo, and starting belt pouches (`2` Frag Grenades, `1` Shield Dome). Drafts open during Calm (phase and wave replicate before the deal so headers and forecasts match). Tab, I, or holding Start on gamepad opens the loadout (tap Start pauses); D-pad inspects, A equips, X moves/swaps, R3 drops, and B cancels/closes. | `ui/starter_picker.gd`, `weapons/weapon_holder.gd`, `weapons/run_loot.gd`, `ui/slot_reel.gd`, `ui/inventory_menu.gd`, `ui/pause_menu.gd`, `ui/item_stat_card.gd`, `weather/weather_manager.gd` |
| Viewmodels and animations | All 24 catalog entries have authored first-person hazmat gloves and equip, fire/use, reload, and return poses driven by the holder's authoritative reload timer, with replicated co-op reload gestures and visible charges on the three-shot Road Flare Launcher. | `weapons/item_pose.gd`, `weapons/gun_models.gd`, `weapons/weapon_holder.gd` |
| Co-op held items | Teammates see the equipped item attached to the animated right glove, including pouch items. The glove mount follows the suit's arm pose and survives cosmetic rebuilds. | `player/player_model.gd`, `weapons/weapon_holder.gd` |
| Crouch | Hold crouch to lower the view and move at crouch speed. The suit bends into a crouched idle and takes alternating low steps while moving. The held item follows the right glove throughout. Protocol 21 carries stance with the 20 Hz transforms and sends it to peers joining a run. Thin snapshots show crouch for every player. | `player/player.gd`, `player/player_model.gd`, `ui/touch_controls.gd`, `docs/open-protocol/CHANGELOG.md` |
| Scrap and vending | Infected drop collectible scrap (3D gears matching the HUD) and have a 5% chance (× players ÷ the enemy-count scale in co-op, so each player sees about the solo rate) to drop an ammo, health (`+20`), or suit (`+25`) pickup. Infected ammo pickups feed every player who is up or downed. Clearing tops every carried ammo type up to half its cap. Solid, covered vending stations have four rotating offers, a five-scrap ammo refill, and a weapon upgrade workbench. The Wave 2 Tuned primary costs 10 scrap. Landed airdrop pallets also block movement. | `enemies/enemy_base.gd`, `weapons/run_loot.gd`, `game/crate_manager.gd`, `crates/supply_station.gd` |
| District supplies | Pinecrest, Harbor Point, and Maple Hollow each have up to ten grounded pickups at reachable landmarks. Use takes Med Tins and Suit Patches into inventory, adds one shared charge from a Decon Charge, or fills the collector's carried reserves from an Ammo Box. An unneeded refill stays available. Each Calm from Wave 2 replaces up to two missing pickups. | `game/env_supplies.gd`, `weapons/world_pickup.gd`, `weapons/run_loot.gd` |
| Supply drops | Starting before wave 2, supplies descend during Calm and target reachable outdoor ground near the squad. A beacon and distance marker guide players to the pallet, and the chute stays visible after landing. Loot scales from surplus to Apex by wave 5. | `game/crate_manager.gd`, `crates/supply_station.gd`, `ui/teammate_markers.gd` |
| Belt pouches | Q equips a Frag Grenade (cap 10) and F equips a Shield Dome (cap 5). Aim with the throw preview and fire to throw. The host synchronizes the equipped pouch, remaining count, and Cloudburst telegraph cues on protocol 19. | `weapons/weapon_holder.gd`, `ui/item_hotbar.gd`, `game/net.gd` |
| Road Flare Launcher | A disposable launcher holds three shots and clears its slot after the final flare. Ammo pickups and vending refills apply to weapons with reserve ammo. | `weapons/flare_launcher.tres`, `weapons/item_catalog.gd`, `weapons/weapon_holder.gd` |
| Signature audio & mix | All 15 guns and 9 items use unique synthesized 44.1 kHz reports, throws, deploys, and blasts. `Sound` separates a `Foley` bus (`-2 dB`), dips music/rain slightly during close attack tells (`12 m`), and enforces 4-tier `WebPriority` voice budgeting on Web. | `tools/audio/gen_gun_sfx.py`, `tools/audio/gen_inventory_sfx.py`, `weapons/projectile.gd`, `game/sound.gd`, `docs/sound-review.md` |
| Cloudburst telegraphs | Cloudburst marks each acid pool's full footprint from launch (`cloudburst_cue.gdshader`), showing rain-front sweep order and leaving ring safe exits clear, with steady visuals in Reduced Flash mode. | `enemies/mister/cloudburst_cue.gdshader`, `enemies/mister/spore_projectile.gd`, `enemies/mister/mister.gd`, `game/game_manager.gd` |
| Shield Dome & combat feedback | Shield Domes pulse amber three times over their final 1.8 s before collapse (steady amber in Reduced Flash mode). Kill-confirmation reticle markers add end-caps and resist non-lethal overwrite, Wave 5 keeps its Acid Storm card subtitle, and pickup popups scale with Large HUD. | `weapons/projectile.gd`, `ui/reticle.gd`, `ui/juice_hud.gd` |
| Mobile touch & Web shell | Landscape multi-touch floating lower-left move stick, per-finger right-side & drag-while-firing look tracking (tap deadzone + delta clamp), padded action/hotbar touch targets, light touch aim assist (look friction, subtle tracking, and headshot-preserving client shot magnetism), full-session vertical phone rotate prompt (`#rotate`), and safe-area/touch-CSS/audio-unlock `web/shell.html`. | `game/touch_input.gd`, `ui/touch_controls.gd`, `ui/touch_controls.tscn`, `ui/item_hotbar.gd`, `ui/map_select.gd`, `weapons/weapon_combat.gd`, `weapons/weapon_holder.gd`, `player/player.gd`, `web/shell.html` |
| Acid puddle unions & boss lucky immunity | Overlapping acid pools merge into non-expanding multi-circle unions (preserving original radii and landing centers, with radical-axis clipped single-alpha fill and continuous outer perimeter rim). Lucky Penny Revolver's one-hit kill no longer triggers on Cumulus or wave minibosses. | `enemies/mister/spore_cloud.gd`, `game/game_manager.gd`, `weapons/projectile.gd`, `weapons/weapon_combat.gd` |
| Boss & miniboss escalation | Cumulus (`1.42x` scale, storm crown rings, `540` sac / `1400` core HP, `18` HP/s rain-heal, `0.35` minimum Acid Storm step, orbiting sacs, multi-glob acid salvos, sac-break retaliation ring + 3-infected summons) and Wave 1–4 minibosses (`2.3x–2.6x` scale, dorsal spore crown & ground aura, `6.2x–8.0x` HP, `1.18x` speed, `1.35x` damage, `0.45x` stagger duration, 6-pool ring & 4-pool sweep on Cloudburst). | `enemies/boss/boss_cumulus.gd`, `enemies/enemy_base.gd`, `enemies/mister/mister.gd`, `enemies/infected_model.gd` |
| Ambient vs. item lightning | Natural ambient storm lightning (`ambient_lightning_struck`) escalates in frequency across waves (`18 s` on Wave 1 down to `4.4 s` on Wave 5 and `2.6 s` in Endless) and never reveals or damages/kills enemies; only item-driven Lightning Rod Spike strikes (`lightning_struck`) reveal, stun, and trigger `conductors` chain kills. | `weather/weather_manager.gd`, `weather/lightning_fx.gd` |
| Thunder and mobile install | Lightning uses a recorded thunderclap and rolling tail, including a mono mix for Web. The mobile Web launcher offers home-screen installation and opens the current build from the stable launch URL. | `assets/audio/CREDITS.md`, `web/shell.html`, `web/fallout.webmanifest` |
| Web loading & combat feedback | Web warm-up spreads surface shader keys one per frame (HUD, puddles, and bolts first) to cut worst cold-load frame stalls nearly in half. The reticle reflects current weapon spread, damage numbers stay legible above VHS, gun reports cut through the mix, and combat music settles quickly after a wave clears. | `game/warmup.gd`, `ui/hud.gd`, `weapons/damage_number.gd`, `weapons/weapon_combat.gd`, `game/sound.gd` |

## Team, milestones and risks

Sam and Drew build the game in three weeks.

| Developer | Owns |
| --- | --- |
| Sam | Networking, lobby, player, weapons and shooting, downed, revive and Turned, decon, crates and cursed weapons, mutation rolls, ping wheel, enemy sync, win and lose |
| Drew | Enemy AI and boss, weather, shelter and suit integrity, lightning, puddles, Pinecrest map, retro and VHS shader, HUD and menus, PSAs, music and sound |

*(The live doc has an embedded timeline chart here; see the link at the top.)*

Each week ends at a gate the team plays together; nothing new starts until the gate passes.

| Week | Gate |
| --- | --- |
| 1 | Two players host, join, move and shoot Drips on a greybox map; the weather cycle runs and syncs |
| 2 | All three enemies, suit integrity, shelter, decon, downed, revive and Turned, slot reel and crates; Pinecrest built from asset packs |
| 3 | Boss, HUD, lobby and results, PSAs, music, retro shader; a full 5-wave run playtested |

## Task list

Each week ends with both of you playing the gate together in 2+ instances.

### Sam

**Week 1**

- [x] Net autoload: WebSocket host and join, peer list, names and colors

  `game/net.gd` owns WebSocket sessions, LAN discovery, ready status, and replicated suit colors and skins.
- [x] Lobby scene with direct IP or LAN join
- [x] Player controller with a MultiplayerSynchronizer on position, rotation and aim

  Nov 19: same authority split, but position and aim travel as a manual RPC rather than a `MultiplayerSynchronizer` — see the note under Technical design.
- [x] Shooting: client effects plus request\_shot RPC; host raycast and damage

  Built by Drew (Nov 19) along with all 4 base weapons; Sam can take it from here for networking tests.
- [x] One base weapon from WeaponData.tres
- [x] GameManager: wave and phase timers
- [x] Enemy sync: MultiplayerSpawner and synchronizer for Drew's Drip

  Nov 19: spawn and despawn by net id plus one batched position packet per tick; no spawner or synchronizer nodes.

**Week 2**

- [x] The other 3 base weapons
- [x] Downed, revive and Turned (Turned player controls a Drip)
- [x] Solo rules: one self-revive per wave, respawn at Clearing
- [x] RNG autoload, LootTable.tres, crates and the 3 cursed weapons
- [x] Mutation roll logic and MutationTable.tres; send the result by RPC
- [x] Tarp pickup (removed December 3, 2026)
- [x] Decon showers with the shared charge pool
- [x] Suit integrity math on the host (Drew sends the exposed state)
- [x] Enemy scaling by player count

**Week 3**

- [x] Double-or-nothing crate
- [x] Ping wheel (enemy, crate, shelter, revive me)
- [x] Win and lose checks
- [x] Disconnect handling: a dropped player does not break the run

  Nov 19: the roster is the list of players, so a drop re-scales the run and frees that player's node; losing the host sends the clients back to the title.
- [x] Results screen stats (kills, revives, times Turned)
- [ ] Export builds for the demo machines

### Drew

**Week 1**

- [x] Greybox Pinecrest with spawn points and shelter spots
- [x] WeatherManager: state machine and storm\_intensity
- [x] Rain particles and fog driven by storm\_intensity
- [x] Enemy\_Base and the Drip with NavigationAgent3D

**Week 2**

- [x] Gutter and Mister
- [x] Shelter detection: roof raycast and Shelter areas; report the exposed state
- [x] Puddles that grow and spawn Gutters
- [x] Lightning flash, enemy outlines and thunder
- [x] Build Pinecrest from Kenney and Quaternius packs

  Done with Kenney City Kit Suburban and Commercial (CC0, in assets/kenney/ with their licenses). Quaternius models are not in yet.
- [x] HUD: health, suit integrity, teammate cards

**Week 3**

- [x] Boss\_Cumulus (fallback: a Mister swarm in an Acid Storm)
- [x] RetroScreen: PS1 shader, dither, VHS overlay
- [x] SlotReelUI that lands on the host's result
- [x] Title, lobby UI and results screen

  The title opens with an animated cassette insert, then offers solo play, hosting, joining, suit customization and settings.
- [ ] PSA screens and recorded voice lines
- [x] Layered synthwave music and sound from asset packs

  The theme continues across the title, lobby and run. Storm intensity and combat raise the bass pulse and percussion, while bosses add brass. The gated drum marks each Downpour. Rain and wind change under shelter. Synthesized cues cover storm phases, infected attacks, shield domes, decon, team pings and cassette transport. Credits are in `assets/audio/CREDITS.md`.

**Risks**

| Risk | Fallback |
| --- | --- |
| Networking added late breaks everything | Week 1 is networking first; every feature is tested in 2 instances |
| Lag makes hits feel wrong | Trust client aim, host checks only that the shot is possible |
| The boss takes too long | Cut to a tougher Mister swarm in an Acid Storm |
| Two people, three weeks is tight | Cut in this order: Double-or-nothing crate, then cursed weapons down to one, then the boss (fallback above) |
| Chance feels unfair | Show every roll on screen; add pity rules (no cursed weapon twice in a row) |


### UI styling ? November 19, 2026

Bundled Barlow Condensed SemiBold (SIL Open Font License in assets/fonts). Title, settings and results share a broadcast grid backdrop, cyan controls and pink highlights. HUD uses the same font, dark status backplates, cyan suit and pink health bars, numeric vitals and larger ammo. Mutation reels and teammate cards share the theme. F9 reveals the debug readout.


Display uses a fixed 960?720 (4:3) canvas with aspect-preserving bars. Road junctions and markings have separated surface heights. World-triplanar map surfaces skip vertex snapping to avoid depth-plane intersections between paving and paint.


### Combat readability and progression ? November 19, 2026

Enemies have a depth-tested acid-yellow silhouette edge. Gutters use a brighter tint. Taking health damage triggers a red edge vignette, TAKING DAMAGE warning and a short impact cue.

Hold right mouse to aim, narrowing FOV and reducing spread and viewmodel bob. Reloading and leaving the active player state release aim. Wave one skips the mutation roll. Rolls begin before wave two, with tall cards showing mutation names and descriptions.

Survive wave one to unlock the Spray Rifle, wave two for the Flare Gun and wave three for Bug Bombs. Unlocks persist in settings.cfg and join the starting inventory on later runs. Cursed guns remain crate rewards. Fixed map signs use extruded TextMesh lettering with the bundled font. Title retains the VHS overlay.

Additional mutation ideas for consideration
- Conductors. Lightning jumps between nearby enemies, rewarding careful positioning.
- Molting. The first hit sheds armor and briefly accelerates the enemy.
- Undertow. Puddles tug exposed players toward their centers.
- Static Charge. Sprinting builds a charge that the next melee attacker receives.
- Pressure Front. Enemies resist bullets but take extra explosive knockback.
- False Clearing. Rain briefly pauses mid-wave while a marked elite arrives.

Escape pauses the solo run and opens Resume, Main Menu and Quit. Resume recaptures the mouse. Main Menu ends the active run before returning to the title.


### Infected and feedback update

Drip, Gutter and Mister now use original articulated low-poly infected models. Drips have teal workwear, Gutters orange clothing and a hunched silhouette, and Misters purple clothing with luminous spore packs. Walking animates the limbs, impacts recoil the body and kills scatter fragments. Gutters telegraph their pounce for 0.65 seconds with an orange ring, commit to a direction, then recover for one second. Chase speed is reduced and contact melee is replaced by pounce damage.

The gameplay HUD is beneath the VHS composite. Health damage uses the red vignette and impact sound. The TAKING DAMAGE text is removed. Suit damage pulses an acid-green edge overlay. F10 opens a debug-build developer menu with phase, wave, lightning, enemy, boss, repair and weapon-grant controls.

### Animation pass

Infected grow into view on spawn, breathe and sway while idle, swing limbs with movement, recoil on hits and swing their arms on attacks. Weapons rise into view on equip and blend into ADS. Menu buttons animate on hover, focus and press. Settings, results, pause and mutation panels fade into view. Health bars ease toward their new value. Existing reload recoil, crate spins, reel stops, boss drift and death fragments remain active. Deferred retro conversion now resolves instance IDs safely after short-lived objects disappear.


### Gunplay and ammo update

Full-size enemies drop a small animated ammo pack on death, capped at 32 packs and expiring after 35 seconds. Within 1.8 m and clear line of sight, packs refill the larger of 40% of each carried gun's magazine or 15% of its reserve cap, up to that cap. Small Splitter copies drop no ammo.

Semi-auto shots have a 0.15-second input buffer. Recoil stacks and settles between shots. White hit markers confirm hits, pink confirms kills and gold X markers confirm headshots. Hitscan headshots deal double damage using each infected type's head-height region. Gutter collision height matches its taller remodeled silhouette. Floating damage numbers show damage applied, capped at remaining health, with gold enlarged headshot numbers and a distinct headshot cue.

Further gunplay ideas for consideration
- Perfect reload. A timed second reload press grants a small temporary handling bonus.
- Rain-charged shells. Remaining exposed charges one electrical shotgun blast.
- Breakable spore packs. Shooting a Mister's backpack bursts its own cloud.
- Last-shell punch. The final shotgun shell grants extra knockback.
- Shelter supply lockers. Spend earned scrap on an ammo refill or weapon mod.
- Ricochet revolver. Marked street signs bounce a shot toward a nearby enemy.

VHS readability uses two composites. The world keeps the coarse pixel grid and tracking effects. HUD, cards, title text, REC and timestamp receive a native-resolution pass with subtle scanlines and subpixel color bleed. Tracking displacement and snow affect the world. Each screen duplicates its shader material to keep title settings local.


### Combat loop and weapon roles - November 19, 2026

- [x] Shotgun crowd control and interruptible shell reloads. The pump loads one shell every 0.48 seconds, can fire between shells, and pierces one additional enemy. Close hits stagger and push enemies, including interrupting a Gutter pounce.
- [x] Rifle burst handling and recoverable aiming recoil. Opening rifle spread is 0.65 degrees, sustained fire adds up to 3.2 degrees, and spread recovers between bursts. Each gun applies a small upward camera kick that settles, reduced during ADS.
- [x] Flare fighting zones. Stuck flares mark a radius, weaken infected speed and attacks by 35%, reduce exposed suit drain by 75%, and thin local rain and fog. Coverage checks line of sight and ends with the flare. Leaky weapons retain their cursed drain.
- [x] Bug Bomb crowd setup. Bombs bounce and attract nearby infected for their 2.8-second fuse, then explode with damage, knockback and puddle clearing.
- [x] Reactive infected. Leg hits slow movement for 1.8 seconds, head hits recoil the head, and knockback cancels attack windups. Drips and Misters anticipate attacks for 0.45 seconds and recover for 0.5 seconds. Melee checks range, facing and walls at impact. Gutters retain their directional pounce and recovery.
- [x] Finite hordes and breathing room. Solo starts with 26 infected and adds eight per wave, modified by the existing player-count and Swarm scaling. Drizzle introduces 35% of the wave, then Downpour introduces the rest. Groups of five to nine arrive at half-second intervals, with eight-second Drizzle breaks and six-second Downpour breaks. The active cap is 30 in solo, bounded at 60 after scaling, and at most three specials are maintained by the director.
- [x] Decisive wave endings. After the minimum Downpour timer and full spawn budget, up to three normal survivors get a five-second cleanup window. Any remaining giant or elite must still be defeated. Clearing has a completion banner and sound. The final Cumulus encounter retains its boss hold and win condition.
- [x] Shelter and exposed rewards. Existing roof protection and navigation funnel pursuers toward shelter entrances. Four marked supply caches on Main Street, the parking lot and park restore partial ammo, health and suit, refreshing each wave. Existing walkable geometry provides open escape routes around these fighting areas.
- [x] Aggressive recovery. Ammo drops remain automatic within 1.8 m and clear line of sight. Full-size Gutters and Misters also have a 40% chance of dropping a small health or suit pickup. Health restores 20 and suit restores 25, capped at their maximums. Full players leave unnecessary pickups in place.

Verification covered the normal Title-to-Play entry, one-shell ammo accounting and interruption, rifle spread recovery, stagger and pounce cancellation, leg shots, bomb attraction, flare protection and expiry, pickup caps, wave cleanup gating and navigation paths through three combat areas. A scripted five-wave simulation reached the win condition with 291 kills and a peak of 18 active infected. Combat and flare effects were also rendered in Godot. These are starting balance values for hands-on playtesting.


### Recorded playtests and UX review - November 19, 2026

The game is named Fallout Forecast, including the title tape and menu branding. Playtest.cmd launches a local Windows recorder with microphone selection. Its opt-in Godot bridge records game audio, phase/scene/combat events, periodic vitals and position snapshots, and F7 screenshot markers. F12 finishes the recording. The external Windows Graphics Capture process records the Direct3D game window and microphone. Afterward, a local Whisper transcription and offline review page provide timestamped feedback, clickable playback, and screenshots. Session folders include AGENT_REVIEW.md for agent handoff and live outside the repository in Videos/FalloutForecastPlaytests. Setup and recovery are described in docs/playtesting.md.

Three independent UX reviews are consolidated in docs/ux-review.md. They prioritize reliable targeting and menu focus, clearer pause ownership, symbol-based mutation cards, distinct pickup models, visible decon charges, a simpler HUD, and aggregation of damage counters. These are review proposals awaiting implementation.

### AAA retro graphics pass - December 3, 2026

A visual-only pass that keeps the PS1 vertex snap, nearest-filtered low-res textures, the 240-line VHS look and the 1987 storm mood, but raises the craft across the board. There are no network changes; `Net.PROTOCOL` stays 20. Expensive effects run on desktop Forward Plus only, and the Web build keeps its cheap path.

- **Lighting and atmosphere** (`weather/`): a procedural storm sky with moon and lightning-lit cloud bellies. Lighting and grading change per phase (cold Calm, green-slate storm, emerald Acid Storm, amber Clearing). Desktop gets volumetric fog with streetlamp light shafts, ACES tonemapping, glow, SSAO and SSIL. Rain uses four GPU layers (core streaks, near-camera streaks, roof and road splashes, a distant curtain). Lightning briefly floods the scene with real shadows from one pooled strike light. Puddles reflect and ripple.
- **Materials** (`retro/ps1.gdshader`, `retro/surface_weather.gd`, `assets/textures/`): 17 repainted 64 × 64 textures and a storm wetness layer (runoff, ripples, sheen, acid staining that builds up over a run). The layer is driven by the global shader parameters `ff_storm_intensity` and `ff_acid_residue`.
- **VHS post** (`retro/retro_screen.gdshader`, `retro/retro_interface.gdshader`): a YIQ camcorder signal model with chroma bleed and delay, luma halo, in-signal bloom, storm-scaled tape noise and dropouts, head-switching noise, and an auto-exposure blowout on lightning plus tears on heavy damage. With retro on, desktop renders 3D at about 720 internal lines (`desktop_internal_lines`).
- **Combat VFX** (`fx/combat_fx.gd`): pooled muzzle blasts, tracers, impacts that depend on the surface, colored ichor, chunky dissolving deaths, layered explosions and a new Shield Dome shell. Four pooled flash lights on desktop, none on Web.
- **Models**: all nine infected and the five hazmat skins were rebuilt (`enemies/models/`, `player/player_model.gd`). Viewmodels, guns, gloves and world pickups use a shared kit and wet-gear shader (`weapons/models/`). Cumulus is a storm-cloud colossus, and Cloudburst and the acid pools were reworked (`enemies/boss/fx/`).
- **Props** (`props/district_dressing.gd` and the per-district builders): visual-only Halloween 1987 set dressing in every district, including power lines, jack-o'-lanterns, barricades, lit windows, forecast CRTs and district landmarks. It adds no collision and no navigation changes.

Measured on the Radeon 780M iGPU at 960 × 720 with retro on and a 26-infected Downpour, p95 frame times were 11.2 ms on Pinecrest, 8.8 ms on Harbor and 7.6 ms on Maple Hollow.

### Interface, borders and spawns - December 3, 2026

- **Helmet visor HUD and menus.** The in-game HUD is drawn as a 1987 hazmat helmet visor. Visor text glows with a phosphor bloom, a slight colour fringe and a faint flicker, and a scanline and grain pass covers all UI. Each storm phase and acid rain has its own glyph. The gun picker, mutation cards, inventory, vending, pause, tape choice and results screens are visor or instrument panels that use gauges, LEDs and key caps instead of prose. The title is a 3D civil-defence ready-room, the Cloud Play lobby is a 3D decon bay with each squadmate's suit, map select is a forecast board, and feats are a patch wall.
- **4:3 everywhere.** The game, HUD and menus always render at 4:3 with black bars. On wide phones the web shell draws the touch controls on the bars: the move stick on the left, and the hotbar, look pad and actions on the right. Narrower screens use the in-game overlay inside the 4:3 frame.
- **Crouch** is fully animated and replicated to other players (`Net.PROTOCOL` 21).
- **Tarp removed.** The Tarp utility, its pickup, ping and HUD indicator, and its RPCs are gone. Shelter now comes from roofs, canopies, shelter areas, Shield Domes and Umbrella Stands.
- **ADS sleeves.** First-person sleeves always run off the bottom of the screen, so aiming never shows the ends of the arms.
- **Natural district borders.** The invisible walls are replaced by visible barriers that hold the collision, with dressed edge strips and fogged backdrops beyond:
  - **Pinecrest:** a National Guard quarantine fence, container checkpoints across Main Street, and a Town Hall on the square, with the town, woods and hills behind.
  - **Harbor:** quarantine fences and gates, a container wall, a sealed tide lock, a moored cargo ship along the south wharf and a breakwater.
  - **Maple Hollow:** a dense treeline, ranger roadblocks, creek culverts, and game trails at the enemy spawns.
  - Enemy spawns read as breaches, trails or manholes.
- **Spawn variety.** Groups of 4 or more spawn from 2–3 directions at fair points (hidden, at least 12 m from every player, not behind them). Each infected keeps its own lane, swings wide at corners and spreads from its neighbours, and some flank. Single-file conga lines dropped from about 30% to about 1%, and host frame time at 60 alive fell from about 12 ms to 4.5 ms.

### Playtest fixes - December 4, 2026

- Station 03 transmitters carry the WX-03 call sign and light the skyline in all three districts. Marge resumes after pause and reacts to empty guns, kill streaks, and nearby Hailstones. District chatter rotates without repeating during a run.
- Civil Defense cabinets stock a standard firearm, special firearm, gear, and healing supplies. Ammo has its own outlet. Med Tins and Suit Patches take half a second to apply. Opening a supply drop plays a spatial sound at the pallet.
- The district picker uses the three named districts and refreshed preview photos. Portraits, starter weapon turntables, and compact suit rewards keep their content inside the cards.
- Maple Hollow has solid verges and a fallback perimeter. Players who fall below the district return to their original spawn pad. Harbor's Market Exit and Maple Hollow's cemetery, water tower, and culvert routes have updated navigation.

After Cumulus falls, Marge finishes the line already on air before offering to sign off or keep the channel open. The Leave and Endless buttons appear when her offer ends. Leave records the victory. Endless starts the next wave. In co-op the first remaining roster peer makes the decision.

Cumulus follows the squad while checking the whole cloud footprint for buildings below its flight path. Sac losses lower its preferred altitude. It climbs before crossing roofs, and its final sac and exposed core stay above street level.
