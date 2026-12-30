<p align="right"><a href="README.md">← Back to docs</a></p>

# The design

The family's fifth asymmetric game, and the first where **nobody knows the sides**. Buses, deathrun, prop hunt and hide and seek all put the sides on the shirt; here a round is a room of people who look alike, one or two of whom are killers, and the whole game is reading behaviour: who wandered off alone, who drew something, who has blood on them, who was standing over the body. So the design's first rule is that nothing the server sends gives a role away, and its second is that everything a person could honestly see is sent.

Built from game-hide-n-seek (maps, doors, toys, the net bridge, the HUD and menus) and mg-prop-hunt (the weapon plumbing), with catching, the blindfold, taunts, beacons and disguises taken out. Where a comment says another game found something, the line was kept because it is still true here.

## A round

1. **The draw** (`MmGame._draw_roles`, at the round's start): `config.murderers_for(n)` murderers by gs-team's `GSTeamRotation` RANDOM over `murderer_history`, so nobody is the murderer twice running while anybody else can be; then `gunners_for(n)` gunners at random from the rest. Both counts are `players_per_*` with a min and a max, and never so many murderers that nobody is left. Every player gets a shirt colour of their own (`MmPlayer.shirt`), never a side colour.
2. **The grace** (`grace_seconds`, default 10): everybody is told their own role and the HUD shouts it; nobody can draw a weapon (`set_weapon_drawn` refuses with "You cannot draw your knife yet.") or fire. People scatter.
3. **Play** (`round_seconds`, default 180): the murderers stalk, the gunners watch, everybody else tries to stay in company.
4. **The decision** (`_check_round`, every tick): bystanders win when no murderer is alive; murderers win when nobody else is; at the buzzer the bystanders win if any of them is alive. The sentence always ends by naming the murderers ("; Ada was the murderer"), the one moment a role becomes public (`revealed`).

## Roles are secret

What decides it: a client that drew every field it was sent would still not know who the murderer is.

- **TEAM and JOIN carry `public_side()`**, which is BYSTANDERS for anybody in the round. On the client every other person is a bystander, so the scoreboard, the spectate list and the chat can not leak a role by grouping.
- **ROLE goes to its owner alone** (`MmNetBridge._tell_role`, on `role_drawn` and again to a joiner or a reconnect mid-round): the side, whether they hold the gun, and the weapon id. The client keeps it as `local_role`, adopts it for itself only, and forgets it at the round's end.
- **DEATH's `by` is always 0**, and the spectate view is sent no killer: a dead player's camera does not turn to the murderer. The dead are told how (`STABBED`, `SHOT`) because a body on the floor tells everybody that much anyway.
- **The dead may free-roam** (G; `mp_freeroam`, on by default, and `mp_forcecamera` above 0 turns it off). It shows nothing a followed camera does not: a dead player may already follow anybody anywhere, and no role is on the wire to draw. What is public (a weapon drawn, a gun in a hand, blood) is the same from any angle. The server owns the mode (`ROAM` request, refusal as a notice, `SPECTATE` carries ROAMING back); the client flies a `GSSpectatorFreeCam`.
- **The final killcam is off (`mm_killcam_seconds` 0) and sends no clip.** The client replays only what it already drew. With it on, ROUND-over (never DEATH, never mid-round) carries the last killer's session, after the reveal, so the replay names nobody earlier than the sentence does. The kill view (the killer's eye) is not used: it would show the murderer to the dead. `headless_net` checks the wire.
- **No team chat**; voice is proximity by default. A murderer pair coordinates the way people in a room would.
- **What is seen, crosses**: `net_armed` (a weapon drawn, or the gun, in a hand), `net_blood`, the SHOT tracer with who fired it, the GUN on the floor and its pickup. These are the clues the game is played on.
- **The operator's console** may list roles (`mm_roles`); a player's chat command may not.
- **Bots are held to the same**: a stand-in knows another's weapon only by seeing it drawn (`MmBots._sees`), a death only when it saw or heard it, and the killer only when it saw the stab.

## The weapon

`MmWeapons` is a table over zee-gs-weapons (knife, shiv, hatchet, mallet, pickaxe, spade, and the gun is zee's pistol): a name, a reach and a cooldown per weapon, drawn from `ZeeWeaponArtTable`'s models in a hand. The art is vendored by `zee-gs-weapons/tools/sync-art.sh .` and `game.sh test` fails when it has drifted; the box shapes are gone. The server owner picks one with `murderer_weapon` (`mm_murderer_weapon`); `melee_range` and `melee_cooldown`, when above 0, override the weapon's own.

- **Holstered by default, drawn with Q** (`HOLSTER_BUTTON`). Drawn, it is in the hand for everybody to see; a murderer bot draws only when nobody else is looking.
- **Solid players are opt-in, and so is their lag compensation.** `mp_solidplayers` is 0 by default; with it and `mp_solidplayers_unlag` both on, a bump is decided against the hulls where the mover's own screen drew them (gs-player-controller's `GSPlayerHullView`, wired in `game/net/mm_hull_view.gd`). Every command then carries `hull_lag_q` (quarter ticks behind its tick) and `hull_back`/`hull_span` (the snapshot pair), appended after the stab lag as one bit when absent; the server records every player's feet after `tick_once`, the client fills the view in `client_tick`, and `MmGame._step` and the predicted `MmPlayerNet._net_simulate` wrap the mover's step in `step_against_view`. A stab and a shot keep their own rewind (`unlag_tick_for`).
- **A stab is a measurement** (`stab_target`): the nearest living body within reach of the eye measured flat (so a crouch or a step does not change it), inside `melee_cone`, with nothing solid between (`_clear_between`, the same shapes the walls are). A swing at nobody still costs the cooldown and is still seen.
- **`draw_seconds` after the draw** before a stab lands, so a drawn-and-stabbed-in-one-tick is not a thing.

## The gun

- **One shot, then `gun_cooldown`.** The ray goes to the first wall (`_wall_along`) and hits the first standing capsule within `HIT_RADIUS` of it (`shot_target`).
- **A miss drops it** (`drop_on_miss`) at the shooter's feet, and the shooter is `gun_banned` for the round. Somebody else may walk onto it and pick it up (`pickup_range`, `may_pick_up`): a living bystander without one, not banned. A murderer can never hold the gun.
- **Shooting a bystander** counts as an innocent (`MmProgress.INNOCENTS`), drops the gun too (`drop_on_innocent`) and, with `innocent_kills_shooter`, kills the shooter.
- **A dead gunner drops it** where they fell; a gun dropped below the map goes to a spawn, since a gun nobody can reach is a round with no gun.
- **The hero**: a gunner who kills a murderer gets `hero_points` and `HEROICS`.

## Blood

gs-sim's `GSSimRoundClock.mystery` per tick: none until `blood_seconds` before the buzzer, then rising in `blood_stages` steps to the whole of it at the buzzer, and one stage more for each kill with `blood_per_kill`. It is drawn by `MmFigure` as dark patches on the shirt and hands, 0..7 on the wire. Blood is the clock's way of breaking a stalemate: a murderer who waited too long is marked.

## The flashlight

gs-flashlight's, on F, for everybody who is alive and in the round: the murderer, the gunner and every other bystander alike (the dead and the benched may not). The server owns on and off (`MmGame.toggle_flashlight`, asked by `MmEvents.Ask.FLASHLIGHT`) and replicates one flag per player (`net_flashlight`); a map whose `environment.ambient_energy` is under the config's floor starts everybody lit, any other starts dark. The flag is not a role tell, so it is public on the wire like blood. The design trade: a lit beam is visible to everyone who can see the player, so a lit beam reveals a hidden murderer (one waiting in the dark gives themselves away by lighting it), and a bystander who lights up is easy to find. Config: `mm_flashlight_*` cvars, `cfg/game/game-murder-mystery/flashlight/game.yml`, a workbench set.

## Falls and joiners

- A fall off the map respawns the person at a spawn point, gun kept: it is never a death, since a death nobody caused would be read as a murder.
- A joiner during PLAY is benched (watching) until the next draw; a joiner during the grace gets a bystander's role.

## Bots

`MmBots` on gs-bot (`GSBotNav`, the shared walking code) and gs-npc-ai's annotations (the places they wander to):

- **Bystanders keep company**: walk towards the nearest knot of living people and loiter there, repicking every few seconds; run from anybody they saw draw or saw standing over a body; fetch a gun they can see on the floor.
- **Gunners hunt the suspicious**: suspicion is what they saw (a weapon drawn, blood, the nearest person to a body that fell in view); past `SURE` they turn and fire when gs-bot's aim is on target.
- **Murderers stalk**: pick somebody with nobody else within `ALONE`, walk up at the crowd's pace, draw only when no third person can see it, stab at arm's length; late in the round they stop waiting for a clean moment.
- **They talk** (`bot_chat`): canned lines from `mm_bot_chat.gd`, rationed per bot and for everybody.

## Maps from other games

The game plays its own maps (`mm_practice` built in; `mm_mansion` and `mm_motel` from murder-mystery-maps) and every Hide & Seek, Prop Hunt and Playlot map mounted under `maps_extra/<game>`. `MmMapDoc.import` reads each foreign kind: Hide & Seek and Prop Hunt documents share this format's boxes, props, doors, toys and lights, so only their spawns are pooled into `players`; a Playlot document's boxes are renamed (`material`, `colour`, `turn`) and its single spawn is ringed. A converted document carries `imported_from`, and `headless_maps` checks each one builds, fits the wire and starts a round. Nothing is copied: a fix to a foreign map is made in its own repository.

## Each map's air

A map document may carry `environment` fog fields (`fog_colour`, `fog_start`, `fog_end` in metres, `fog_max`), a `weather` block (gs-weather's `GSWeatherDoc`: snow or rain volumes, wind; refused when it does not parse) and `ambience` / `ambience_indoor` (names of gs-audio's stock beds). `MmMap` hands the fog to gs-lighting's `light_document` (never a second environment), applies the weather through a `GSWeather` child and advances it each frame with the camera; `MmAudio.on_map_doc` plays the beds. A map without them keeps the old 120 m haze. The importer fills them from the author's file; [murder-mystery-maps](../../murder-mystery-maps/README.md) says how.

## Not done yet

- **gs-server-deploy and gs-bootstrap do not know this game yet** (no content entries; not in `projects.tsv`).
- **`GSGameClient`**: `MmClient` adds it as `platform` (API level 11): the cover, settings and menu, console, Tab, M, the pointer and the input block are its.
- **Tuning with people**: reach, cooldowns, the grace and the blood are first guesses.

## Still loading

A seat whose client is still behind its loading cover cannot see, so the server does not let it be killed or drawn a role. `MmGame.harm_gate` (filled by `MmModule` from gs-game's `can_peer_be_harmed`, unset offline so every bot suite is unchanged) is asked by the combat resolver's `adjust`, the one place every stab, shot and slain shooter passes, and by `stab_target` and `shot_target`, so a swing or a bullet goes past a covered seat and costs a gunner no innocent. An admin's slay or slap carries `context.admin` and passes; a fall is a respawn and passes. The draw (`_draw_roles`) picks murderers and gunners among loaded seats and falls back to everybody when too few are loaded. `GSGameClient` reports the cover from the gate's `opened` and `closed`. `examples/dedicated` checks it over a real socket; `tools/render_cover` renders the cover and the frames after it lifts (`screenshots/`).

## Lag compensation

A stab and a shot are judged against the other bodies where the shooter drew them. Each movement command carries `view_lag_q` (quarter ticks the client drew everybody behind the command's tick, sent only while a button is down); the bridge hands it to `MmPlayer.view_lag`, and `MmGame.unlag_tick_for` caps it at `max_unlag_ms` (`mm_max_unlag_ms`, 1000 by default, 0 off). `stab_target` and `shot_target` read bodies through `body_position`, which looks up `MmGame`'s own per-tick trail (2 s) while `_rewind_to` is set; the shooter is never moved and nothing is moved at all, only read. The trail is held by gs-sim when the library has it (`mm_native_unlag`; `MM_UNLAG_VERIFY=1` runs the script beside it), in `_trail` otherwise. Bots and local players send -1 and see the present. `headless_net` checks the wire field, a shot at the remembered spot hitting, a lag past the cap missing, and a real kill through `attack_now`.

## maps.yml: which maps rotate

`cfg/maps.yml` (layered over a shipped `res://maps.yml`; the `--config` directory is searched; `sv_map_rotation_file`) is gs-map's `GSMapRotationFile`. This game's catalogue holds documents, not `GSMapDef`s, so `MmGame.apply_rotation` rebuilds a shadow `GSMapCatalogue` from it and lets the file mark `in_rotation` there; `MmGame.in_rotation(id)` reads the mark. The next-map draw (`rotation_pool`, in the file's order, `cycle` honoured) and the vote's ballot and nominations use it; `mm_maps` and the map menu mark the rest `(not in rotation)`, and `mm_map <id>` and the menu still play them. A rotation matching nothing plays every installed map; no file changes nothing. The file's `commands:` block renames gs-vote's commands and this game's own `mm_maps`, `mm_reload` and `mm_map` (roles of those names, no prefix).
