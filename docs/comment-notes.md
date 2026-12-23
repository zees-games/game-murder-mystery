# Design notes moved out of the code

The longer reasoning that used to sit above code in the files below, kept here when the comment was cut to its summary. Each entry starts with the line that stayed in the code.

## `examples/headless_mapdrop.gd`

- Maps handed to Murder Mystery outside the game (MmMapImport.wire on gs-map's GSMapImport): checked, copied, listed. Maps handed to Murder Mystery outside the game (MmMapDrop through gs-map's GSMapDropIntake, API 26): a map document or a folder of them, dragged onto the window, dropped on the executable or named by `--map-path=`. Each is checked as the catalogue checks one, copied to user://maps and listed at once; anything else is refused out loud with what the game takes, and a client of a server refuses every drop. [codeblock] ./game.sh test headless_mapdrop [/codeblock]

## `examples/headless_native_doors.gd`

- [method MmDoors.door_for] and [method MmDoors.near_swing] asked of gs-sim's `GSSimDoorReach` answer as the script does. Which door somebody would use ([method MmDoors.door_for]) is asked of gs-sim's `GSSimDoorReach` when the library is there, and it must answer as the script does: seeded poses (shut, open, flipped, part way), eyes round each door and aims any way (some none at all) and reaches on every map with doors give the same door to the bit; a world built with [member MmDoors.native_reach] off keeps the script and answers the same; and a bot round with [member MmDoors.reach_verify] on re-runs the script beside every live ask with no difference. The same for the swinging doors near a walk ([method MmDoors.near_swing], [member MmDoors.native_near], [member MmDoors.near_verify]). With no library the native half is skipped; [code]GS_SIM_REQUIRE_NATIVE=1[/code] (CI) fails instead.

## `examples/headless_native_sight.gd`

- The bots' line of sight asked of gs-sim's `GSSimSightRay.clear_to` answers as `_clear_between(a, b, true)` does. The bots' line of sight ([code]_los[/code]) is asked of gs-sim's `GSSimSightRay.clear_to` when the library has it, and it must answer as the game's `_clear_between(a, b, true)` does: seeded rays over every map (some too short to cast, some from inside the furniture) give the same answer to the bit; [member MmBots.native_sight] off keeps the script; and a bot round with [member MmBots.sight_verify] on re-runs the script beside every live ray with no difference. With no library the native half is skipped; [code]GS_SIM_REQUIRE_NATIVE=1[/code] (CI) fails instead.

## `examples/headless_native_people.gd`

- The bots' step round each other and their nearest person ([member MmBots.native_people], gs-sim's `GSSimCrowdStep`) answer exactly as the script does. Seeded crowds (some dead, some watching, some on top of one another) are asked both ways on the practice house; then a whole bot round runs with [member MmBots.people_verify], the script beside every live answer; [member MmBots.native_people] off makes no table; and a game's own `_step_round_people` or `_nearest_to` is the one that runs with it on. The table is only read inside `drive`: a death asks for the nearest person after bodies have moved, so it is answered in script. The same table answers the largest group (`_crowd`), the murderer's choice (`_pick_victim`), who is watching (`_witnesses`) and whose weapon or blood is worth a look (`_marked`), counted in [member MmBots.native_company]; each keeps its `_script` twin, and an override of any of them wins (`game/mm_native.gd`).

## `game/mm_catalogue.gd`

- id -> the listing of a map: `name`, `blurb`, `author`, `props` (a count), `imported_from` and `thumbnail`. id -> the listing of a map: `name`, `blurb`, `author`, `props` (a count), `imported_from` and `thumbnail` when it has them. Not the document: a catalogue of every pack's maps held whole is a few hundred megabytes of nested arrays that only the map being played ever needs, so [method doc] reads one back from its file when it is built.

## `MmMapImport.wire` (game/mm_map_import.gd)

- Maps handed to Murder Mystery outside the game (drag, drop or `--map-path=`), through gs-map's GSMapDropIntake. Maps handed to Murder Mystery outside the game: a map document (`.json` of kind `murder_map`, or another game's it imports) or a folder holding some, dragged onto the window, dropped on the executable or named by `--map-path=<path>`, through gs-map's GSMapDropIntake (API 30). Solo only: each document is checked as the catalogue checks one ([method MmMapDoc.parse_json]), copied to `user://maps/<id>.json` (read on every start) and joins the open catalogue at once, so M offers it. Anything else (a converted BSP folder, a zip, a text file) is refused out loud with what the game takes. A shared document acceptor in gs-map would replace this file (nightly map-drop-games-1).

## `game/mm_weapons.gd`

- The murderer's melee weapons: zee-gs-weapons ids, art from `ZeeWeaponArtTable`; reach and cooldown are this game's. The murderer's melee weapons, and how each is drawn. The weapons are zee-gs-weapons': an id here IS a zee weapon id (knife, shiv, hatchet, mallet, pickaxe, spade) and the gun is zee's pistol, so the model, its size and its look come from `ZeeWeaponArtTable` and the game vendors the art with `zee-gs-weapons/tools/sync-art.sh`. What stays here is this game's own rule per weapon, a reach and a cooldown, picked by id (`mm_murderer_weapon`). [b]A weapon is drawn in the hand's space[/b] (x right, y up the blade, z forward; the gun's barrel along -z).

## `tools/visual_qa.gd`

- Visual QA for the people and what they hold (gs-game docs/visual-qa.md), first-person plus two outside cameras. Visual QA for the people and what they hold (gs-game docs/visual-qa.md): one item per person (the six atlases, empty-handed) and per held thing (each melee weapon and the gun, on a person), each with a first-person camera (your own arms on the weapon, as MmClient draws them) and the two outside cameras. Clips are seeked frame by frame, so reruns draw the same pictures. `bash tools/visual_qa_shot.sh --only knife --clips walk,strike` Items: person_a .. person_k, knife, shiv, hatchet, mallet, pickaxe, spade, gun.
