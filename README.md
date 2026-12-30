![Murder Mystery banner](https://raw.githubusercontent.com/zees-games/game-murder-mystery/main/docs/banner.png)

Murder Mystery is a 3D multiplayer game of hidden roles. Everybody looks the same. One or two players are **murderers**. Everybody else is a **bystander**, and one or two bystanders also carry a **gun** with a single shot. Nobody knows anybody's role but their own. Find out who the murderer is before they get to you.

It is built on [Godot 4](https://godotengine.org/), the [**GameSpice**](https://gamespice.net) platform and addon collection.

Everything in this repository is open source under the MIT license. The only closed part is the website back-end it can sign in through. If you do not want to use GameSpice, you can plug in your own sign-in back-end.

Murder Mystery is one of [Zee's Games](https://zeesgames.com), a collection of open source multiplayer games built on the GameSpice platform and run on live servers. Claude Code wrote it and helps maintain it. The code is MIT. If something breaks or feels wrong, open an issue on the tracker.

## Screenshots

Captured in-game at 1280x720 on Factory Winter.

<table>
<tr>
<td><img src="https://raw.githubusercontent.com/zees-games/game-murder-mystery/main/docs/screenshots/role-bystander.png" alt="Bystander: stay alive and watch who has a weapon out."><br>Bystander: stay alive and watch who has a weapon out.</td>
<td><img src="https://raw.githubusercontent.com/zees-games/game-murder-mystery/main/docs/screenshots/role-murderer.png" alt="Murderer: the knife is drawn, and anybody who sees it knows."><br>Murderer: the knife is drawn, and anybody who sees it knows.</td>
</tr>
<tr>
<td><img src="https://raw.githubusercontent.com/zees-games/game-murder-mystery/main/docs/screenshots/role-gunner.png" alt="Gunner: a bystander holding the one-shot gun."><br>Gunner: a bystander holding the one-shot gun.</td>
<td><img src="https://raw.githubusercontent.com/zees-games/game-murder-mystery/main/docs/screenshots/stab.png" alt="A stab lands: the victim falls and the HUD logs the kill."><br>A stab lands: the victim falls and the HUD logs the kill.</td>
</tr>
<tr>
<td><img src="https://raw.githubusercontent.com/zees-games/game-murder-mystery/main/docs/screenshots/body-found.png" alt="A body on the snow, with the blood left behind."><br>A body on the snow, with the blood left behind.</td>
<td><img src="https://raw.githubusercontent.com/zees-games/game-murder-mystery/main/docs/screenshots/scoreboard.png" alt="The Tab scoreboard: alive and out, with points and time."><br>The Tab scoreboard: alive and out, with points and time.</td>
</tr>
</table>

## How it plays

Each round starts with a short grace period (10 seconds by default). Everybody is told their own role, and only their own, and scatters. No weapon can come out yet. Then the round runs for 3 minutes by default.

- **Bystanders** carry nothing. Stay with other people, watch who wanders off alone, and keep away from anybody with something in their hand.
- **The gunner** is a bystander with a gun. One shot, then a few seconds to reload. A miss drops the gun where you stood, and you cannot pick one up again this round. Any other bystander can walk onto it and take it. Shooting an innocent bystander drops it too.
- **The murderer** carries a knife (or the weapon the server picked: shiv, hatchet, mallet, pickaxe or spade). It is put away at first and nobody can see it. Press **Q** to draw it, and everybody near you can then see it. Get somebody alone, draw, and strike at arm's length.
- **Blood.** In the last minute, blood starts to show on the murderer, and more with every kill.
- **Doors.** Press **E** at a door to open or shut it. A shut door blocks knives and bullets.
- **Toys.** Every map has things to kick, push and press.
- **Falling** off the map puts you back at a spawn point.

The bystanders win if every murderer is dead, or if the clock runs out with a murderer still alive. The murderers win if nobody else is left. At the end of the round everybody is told who the murderer was.

By default a win is worth 10 points to everyone on that side, a kill 5, shooting a murderer 15 and surviving 5. Kills, deaths, innocents shot and the rest go to your stats and the GameSpice leaderboards.

The murderer is picked at random, and never the same person twice in a row when someone else could be. Players who join during a round watch until the next one.

## Maps

The game ships a small practice house, so a server with no maps still works. The rest come from [murder-mystery-maps](https://github.com/zees-games/murder-mystery-maps): 3 maps made for this game and 14 converted from community maps. See that repository for the full list and credits.

| Map | What it is |
| --- | --- |
| Practice house | A small house with a kitchen, a living room and a garden with toys (built into the game) |
| Blackwood Mansion | A dark two-storey house with a hall, a library, a cellar and grounds |
| Lonely Pines Motel | A roadside motel at dusk: rooms off an outside walkway, an office, a diner and a back lot |
| Open Yard | A big grass yard with a long hall, a three-storey office tower and a pool |
| Converted maps | 14 more, for example Greenwood Estate, Airbus, Warehouse and Mountain Resort |

The maps of Hide & Seek, Prop Hunt and Playlot also work here. The game reads their map packs as they are from `maps_extra/` and starts everybody at the spawn points.

## Controls

| Key | Action |
| --- | --- |
| WASD / mouse | Move and look |
| Shift | Sprint |
| Alt | Walk quietly |
| Ctrl | Crouch |
| Space | Jump |
| Mouse 1 | Stab (murderer, weapon drawn) or shoot (with the gun) |
| Q | Draw or put away the weapon (murderer) |
| E | Open or shut a door; kick, push or press the toy you are looking at |
| V | Talk (voice, heard by people near you) |
| F | Flashlight for everybody still in the round. A lit beam can be seen by anyone who can see you, a hiding murderer included. |
| F5 | First or third person |
| G | Free camera, once you are out of the round |
| Y | Chat |
| Tab (hold) | Scoreboard |
| H | Help: the goal, the rules and every key as you have it bound |
| M | The map list (the server's owner picks the map; everyone else votes) |
| Esc | Menu: settings (every key can be rebound), help and leave |

## Getting started

You need [Godot 4.7](https://godotengine.org/download). The game uses many GameSpice addons, each in its own repository. The easiest way to get everything is [gs-bootstrap](https://github.com/gamespice-platform/bootstrap), which lists this game in its project table. It clones each project and links the addons and map packs into it. Then:

```bash
cd projects/game-murder-mystery
./game.sh
```

| Command | What it does |
| --- | --- |
| `./game.sh` | Play offline against bots |
| `./game.sh online` | Start a local server and the browser client, and print the link to open |
| `./game.sh online down` | Stop them |
| `./game.sh server` | Start a local dedicated server only |
| `./game.sh test` | Check every script and run every test suite (`./game.sh test headless_net` for one) |
| `./game.sh shot` | Save a screenshot to `screenshots/` (`tools/shot.sh` lists the views) |
| `./game.sh help` | List all options |

## Running a server

Settings are console variables ("cvars"). Set them in the server's config, on the command line, or live from the console. Most take effect from the next round. All are listed in `game/mm_config.gd` with their defaults, and each can also be given as an option, for example `--mm-round-seconds=240` or `--mm-murderer-weapon=hatchet`. `--mm-map-ids=<ids>` limits a server to some maps.

| Setting | Default | What it does |
| --- | --- | --- |
| `mm_grace_seconds` | 10 | Seconds at the start with roles told and no weapons |
| `mm_round_seconds` | 180 | How long a round is played |
| `mm_players_per_murderer` | 12 | One murderer for every this many players |
| `mm_min_murderers` / `mm_max_murderers` | 1 / 2 | Fewest and most murderers (most 0 = unlimited) |
| `mm_players_per_gunner` | 12 | One gun for every this many players |
| `mm_min_gunners` / `mm_max_gunners` | 1 / 2 | Fewest and most guns (most 0 = unlimited) |
| `mm_murderer_weapon` | `knife` | `knife`, `shiv`, `hatchet`, `mallet`, `pickaxe` or `spade` |
| `mm_melee_range` | 0 | Metres a stab reaches (0 = the weapon's own) |
| `mm_melee_cooldown` | 0 | Seconds between stabs (0 = the weapon's own) |
| `mm_melee_cone` | 40 | Degrees either side of the aim a stab still lands |
| `mm_draw_seconds` | 0.35 | Seconds after drawing before a stab lands |
| `mm_gun_cooldown` | 3 | Seconds between shots |
| `mm_gun_range` | 120 | Metres a shot reaches |
| `mm_drop_on_miss` | 1 | A miss drops the gun |
| `mm_drop_on_innocent` | 1 | Shooting a bystander drops the gun |
| `mm_innocent_kills_shooter` | 0 | Shooting a bystander also kills the shooter |
| `mm_pickup_range` | 1.1 | Metres from a dropped gun that picks it up |
| `mm_blood_seconds` | 60 | Blood starts this long before the end (0 = never) |
| `mm_blood_stages` | 4 | Number of blood steps |
| `mm_blood_per_kill` | 1 | One step more for each kill |
| `mm_murderer_speed` | 1.05 | The murderer's speed compared with everybody else's |
| `mm_doors` | 1 | 1 = E opens and shuts doors |
| `mm_rounds_per_map` | 3 | Rounds on a map before the next one |
| `mm_max_unlag_ms` | 1000 | Most a shot may be compensated for the shooter's lag (0 = off) |
| `mm_bot_chat` | 1 | Bots say things |
| `mm_autobhop` | 0 | 1 = hold jump to keep hopping |
| `bot_quota` | 6 | Bots keep the round at this many players; each person who joins replaces one |
| `mm_vote_after` | 20 | Seconds into a map's last round before the vote opens |
| `mp_forcecamera` | 0 | Who a player who is out may watch: 0 anybody, 2 nobody (1 is own side) |
| `mp_freeroam` | 1 | 1 = a player who is out may fly a free camera |
| `mp_freeroam_speed` | 8 | Free camera speed in metres per second |

A value under a setting's least (a round is 30 seconds at least, a gun reaches 5 metres, a stand-in count 0) is refused with a warning in the log and the old value stays; it is never bent into range. There is no most, except the two real limits: a stab's cone is 90 degrees at most and `mm_spectate_camera` is 0 to 2. 0 as `mm_max_murderers` or `mm_max_gunners` means no most. The per-map files (`cfg/.../gs_map/map/`) follow the same least and have no most either.

Console commands:

| Command | What it does |
| --- | --- |
| `mm_status` | The round, the map, and how many are alive |
| `mm_roles` | Who is what this round (the server's own console only) |
| `mm_maps` | The maps the server has, and any it refused (with the reason) |
| `mm_map <id>` | Play this map next |
| `mm_reload` | Read the map folder again, for the next map |
| `mm_say <text>` | Say something to everybody, as the server |
| `mm_net` | What the network code is doing |

Admin commands come from [gs-moderation](https://github.com/gamespice-platform/moderation).

## Testing

| Suite | What it covers |
| --- | --- |
| `headless_config` | The settings and their config files |
| `headless_workbench` | The F9 workbench rows |
| `headless_mapcfg` | Per-map config files |
| `headless_run` | The game itself: draw, grace, weapon, gun and its drops, blood, winning, falls, joiners, doors, toys, bots, help and the map menu |
| `headless_maps` | The maps in full, and every Hide & Seek, Prop Hunt and Playlot map for what playing it here needs |
| `headless_bots` | Bots play whole rounds against each other |
| `headless_net` | A server and a client in one process: roles stay secret on the wire, stabs, shots, dropped guns, doors, toys |
| `dedicated` | A real server: boots, loads the game, runs its commands, a round of bots, the map vote |

[`CLAUDE.md`](CLAUDE.md) has the contributor rules and [docs/](docs/README.md) the reasoning.

## Known gaps

- Not yet tried in a browser with many people. The weapon reach, gun cooldown and blood timing are first guesses.
- The round sounds are made in code and are placeholders.

## Built on

The game vendors these GameSpice addons, each in its own repository: [gs-core](https://github.com/gamespice-platform/core), [gs-input](https://github.com/gamespice-platform/input), [gs-profile](https://github.com/gamespice-platform/profile), [gs-profiler](https://github.com/gamespice-platform/profiler), [gs-lighting](https://github.com/gamespice-platform/lighting), [gs-entity](https://github.com/gamespice-platform/entity), [gs-physics](https://github.com/gamespice-platform/physics), [gs-player](https://github.com/gamespice-platform/player), [gs-player-controller](https://github.com/gamespice-platform/player-controller), [gs-combat](https://github.com/gamespice-platform/combat), [gs-props](https://github.com/gamespice-platform/props), [gs-team](https://github.com/gamespice-platform/team), [gs-match](https://github.com/gamespice-platform/match), [gs-ui](https://github.com/gamespice-platform/ui), [gs-settings](https://github.com/gamespice-platform/settings), [gs-menu](https://github.com/gamespice-platform/menu), [gs-console](https://github.com/gamespice-platform/console), [gs-fx](https://github.com/gamespice-platform/fx), [gs-net](https://github.com/gamespice-platform/net), [gs-sim](https://github.com/gamespice-platform/sim), [gs-server](https://github.com/gamespice-platform/server), [gs-game](https://github.com/gamespice-platform/game), [gs-workbench](https://github.com/gamespice-platform/workbench), [gs-chat](https://github.com/gamespice-platform/chat), [gs-voice](https://github.com/gamespice-platform/voice), [gs-moderation](https://github.com/gamespice-platform/moderation), [gs-spectate](https://github.com/gamespice-platform/spectate), [gs-audio](https://github.com/gamespice-platform/audio), [gs-weather](https://github.com/gamespice-platform/weather), [gs-stats](https://github.com/gamespice-platform/stats), [gs-achievements](https://github.com/gamespice-platform/achievements), [gs-cloud](https://github.com/gamespice-platform/cloud), [gs-auth](https://github.com/gamespice-platform/auth), [gs-user](https://github.com/gamespice-platform/user), [gs-user-avatar](https://github.com/gamespice-platform/user-avatar), [gs-platform](https://github.com/gamespice-platform/platform), [gs-map](https://github.com/gamespice-platform/map), [gs-vote](https://github.com/gamespice-platform/vote), [gs-bot](https://github.com/gamespice-platform/bot), [gs-npc-ai](https://github.com/gamespice-platform/npc-ai), [gs-spawn](https://github.com/gamespice-platform/spawn), [gs-player-char](https://github.com/gamespice-platform/player-char), [gs-animation](https://github.com/gamespice-platform/animation), [gs-save](https://github.com/gamespice-platform/save), [gs-camera](https://github.com/gamespice-platform/camera), [gs-replay](https://github.com/gamespice-platform/replay), [gs-mobile](https://github.com/gamespice-platform/mobile), [gs-flashlight](https://github.com/gamespice-platform/flashlight), [gs-bot-record](https://github.com/gamespice-platform/bot-record), [gs-sql](https://github.com/gamespice-platform/sql), [gs-weapon](https://github.com/gamespice-platform/weapon), [gs-player-class](https://github.com/gamespice-platform/player-class), [gs-server-query](https://github.com/gamespice-platform/server-query), [gs-npc](https://github.com/gamespice-platform/npc); and the shared packs [zee-gs-weapons](https://github.com/zees-games/zee-gs-weapons). The addon list is the manifest that [gs-bootstrap](https://github.com/gamespice-platform/bootstrap) reads to link them in.

## More from Zee's Games

These games all run on the same GameSpice addons, so they are the best place to see what the platform can do.

| Game | What it is | Source |
| --- | --- | --- |
| [Fatal Contact](https://zeesgames.com/fatal-contact) | Fast first-person deathmatch with GunGame and classic Surf Deathmatch maps. | [game-fatal-contact](https://github.com/zees-games/game-fatal-contact) |
| [Airdrift](https://zeesgames.com/airdrift) | Bunny hop and surf timer runs with Source-style movement and leaderboards. | [game-airdrift](https://github.com/zees-games/game-airdrift) |
| [Playlot](https://zeesgames.com/playlot) | A physics sandbox: spawn props, NPCs and weapons and build whatever you like. | [game-playlot](https://github.com/zees-games/game-playlot) |
| [Hungario](https://zeesgames.com/hungario) | Steer a hungry monster, eat to grow and outlast everyone else. | [game-hungario](https://github.com/zees-games/game-hungario) |
| [Buses From Hell](https://zeesgames.com/buses-from-hell) | Survive one or more crazy bus drivers trying to run you over. | [mg-buses-from-hell](https://github.com/zees-games/mg-buses-from-hell) |
| [Smash Copter](https://zeesgames.com/smash-copter) | Stay on wobbly platforms while a cannon rains props down on you. | [mg-smash-copter](https://github.com/zees-games/mg-smash-copter) |
| [Zombie Zone](https://zeesgames.com/zombie-zone) | Co-op zombie survival: escape through the city or survive waves. | [game-zombie-zone](https://github.com/zees-games/game-zombie-zone) |
| [Hide n Seek](https://zeesgames.com/hide-n-seek) | Hide as yourself; every hider caught joins the hunt. | [game-hide-n-seek](https://github.com/zees-games/game-hide-n-seek) |
| [Prop Hunt](https://zeesgames.com/prop-hunt) | Disguise as furniture and keep still while blindfolded hunters search. | [game-prop-hunt](https://github.com/zees-games/game-prop-hunt) |
| [Deathrun](https://zeesgames.com/deathrun) | Run a trap-filled course while the activators press every button they have. | [game-deathrun](https://github.com/zees-games/game-deathrun) |
| [Wipeout](https://zeesgames.com/wipeout) | Obstacle courses over water: sweeper arms, big balls and a fight at the finish. | [mg-wipeout](https://github.com/zees-games/mg-wipeout) |
| [Dangerous Delivery](https://zeesgames.com/dangerous-delivery) | Haul loads up mountain roads with no guard rails. Riskier runs pay more. | [mg-dangerous-delivery](https://github.com/zees-games/mg-dangerous-delivery) |
| [Look At Me](https://zeesgames.com/look-at-me) | Two dark houses, fifty levels, and witches walking every room. | [mg-look-at-me](https://github.com/zees-games/mg-look-at-me) |

Every game, its maps and its servers: [zeesgames.com](https://zeesgames.com).

## Credits

| Asset | Author / source | License |
| --- | --- | --- |
| Godot Engine logo (boot splash) | Andrea Calabró, [godotengine.org](https://godotengine.org/press/) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| Furniture (72 models rebuilt with their own palette) | Kenney, Furniture Kit, via `art-src/build_props.py` (see `assets/props/furniture/CREDITS.md`) | CC0 |
| Trees, plants, rocks | Kenney, Nature Kit; colours toned down at load | CC0 |
| The two climbing trees | Made for this game in the Nature Kit's style, `tools/climb_trees.py` | CC0 |
| Players | Quaternius, [Zombie Apocalypse Kit](https://quaternius.com/packs/zombieapocalypsekit.html), skinned from Kenney's blocky kit ([kenney.nl](https://kenney.nl)), via gs-player-char | CC0 1.0 |
| Converted maps: floors, walls, ceilings, roofs | [Poly Haven](https://polyhaven.com) and [ambientCG](https://ambientcg.com) photographs, resized to 512 px (see `assets/polyhaven/License.txt`) | CC0 |
| Hand-built maps: floors, walls, roofs | Kenney, Prototype Textures under a pastel | CC0 |
| Hollow Hill's flooded cellar | ambientCG [Foam003](https://ambientcg.com/a/Foam003), tinted blue-green | CC0 1.0 |
| Weapons (melee and the pistol) | zee-gs-weapons, vendored by `tools/sync-art.sh`; Kenney Weapon Pack, Blaster Kit, Survival Kit and a low-poly gun set (licences beside the models in `assets/`) | CC0 |
| Glass, boards, lockers, lines | Drawn in code | None needed |
| Fog, sun, sky, snow and ambience of converted maps | Each map's own settings; sound is gs-audio's stock only | CC0 |
| Footsteps | Kenney, Impact Sounds (see `addons/gs_audio/stock/CREDITS.md`) | CC0 |
| Ambience beds | Generated by gs-audio | CC0 |
| Toys | [gs-props](https://github.com/gamespice-platform/props), drawn in code; sounds from Kenney (Impact, Interface, Foley, Digital Audio) plus a horn made for it (see `addons/gs_props/toys/sounds/CREDITS.md`) | CC0 |
| Death sounds | Kenney, via gs-player-char | CC0 |

If you made one of these maps or assets and want it removed, open an issue.

## Documentation

- [`docs/design.md`](docs/design.md): a round, roles and why they are secret on the wire, the weapon, the gun and its drops, blood, falls and joiners, bots, maps from other games, what...
- [`docs/doors.md`](docs/doors.md): doors: state, the use key, the sweep, prediction against a door.
- [`docs/history.md`](docs/history.md): bugs and decisions worth keeping.
- [`docs/soak.md`](docs/soak.md): the bot soak (./game.sh soak), what it counts as stuck, and the first findings per map.
- [`docs/testing.md`](docs/testing.md): the five suites, the rules for a check, rendering.

## License

MIT. See [LICENSE](LICENSE). The Kenney art is CC0, which is public domain.
