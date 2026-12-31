extends RefCounted

const MmGame := preload("../mm_game.gd")

## The wire format for everything that is not a snapshot or an input. Encoders and decoders in pairs; `headless_net`
## round-trips every one, since nothing else checks they are inverses. [b]The map travels whole[/b]: `MAP` carries the
## normalised document, deflated (see [MmMapDoc]); after that only sides (`TEAM`, `ROLE`), shots and guns change.

enum Kind {
	## Who you are, how fast the server ticks, and how long each part of a round is.
	HELLO,
	## The map, as a document. Build it from this.
	MAP,
	## A player is in the world: net id, name, side, face.
	JOIN,
	LEAVE,
	## A player changed sides: the draw at the top of a round.
	TEAM,
	## The round clock and the numbers a client cannot count for itself.
	CLOCK,
	## A round began or ended, and who won.
	ROUND,
	## The round moved on: grace, play.
	PHASE,
	## Somebody is out, and what did it.
	DEATH,
	## Text for one player.
	NOTICE,
	## One routed chat line.
	CHAT,
	## What this one player's camera is on now that they are out. To its owner only.
	SPECTATE,
	## Your own role this round: side, whether you hold the gun, the weapon's id. To its owner
	## only, and never anybody else's: see docs/design.md "Roles are secret".
	ROLE,
	## A shot: who fired, from where, to where it stopped, and whether it hit somebody.
	SHOT,
	## A door set off: which, which way, and the tick it went. A joiner is sent one per door
	## that has moved this round.
	DOOR,
	## The map's toys' net ids in toy order, then the map's id (both ends build the toys in the
	## same order from the map). Sent after MAP, and to a joiner after theirs; a client registers
	## them whether it has that map or not, and pairs them when it does.
	TOYS,
	## A gun lies on the floor (dropped), or is gone from it (taken): its id and where.
	GUN,
	## One piece of a map too large for one MAP ([constant MmMapDoc.PART_BYTES] and up): its
	## index, how many pieces, the whole size, then the bytes. Sent in order instead of MAP; a
	## client joins them and builds as from a MAP. Appended, so every kind before it reads the same.
	MAP_PART,
}

enum Ask {
	## I have built my world and can receive. Tell me everything in it.
	READY,
	## I typed a line. The server decides what channel it lands on and who hears it.
	SAY,
	## I am out: show me the next person, the previous one, or the other camera.
	SPECTATE,
	## I am out: take me into the free camera, or back onto a player from it.
	ROAM,
	## Switch my flashlight.
	FLASHLIGHT,
}

## The bodies themselves are written and read in Rust (gs-sim, `murder/net/events.rs` and `roster.rs`); the kinds and
## the widths here are what both sides agree on.
const NAME_BYTES := 64
const ID_BYTES := 64
const TEXT_BYTES := 256

## The most one MAP or MAP_PART carries: a piece ([constant MmMapDoc.PART_BYTES]) and its
## header. Not a limit on a map: a larger one goes as several MAP_PARTs.
const MAP_BYTES := 65536 + 16

## The most an avatar document may take in a JOIN. One slot is about eighty bytes; the rest
## is room for slots this game does not have yet, and a cap that a hostile document cannot
## talk its way past.
const AVATAR_BYTES := 1024

## Where a body may be, in metres, on the wire. [b]Read from [MmGame], not written here[/b]: a quantised position is
## decoded against this range, so two files holding two numbers put the thing somewhere else (game-fatal-contact had 256 against
## 128 in two files that each looked right).
const WORLD_EXTENT := MmGame.NET_WORLD_EXTENT
const POS_BITS := 24

## The round clock, in seconds. Well past anything the configuration allows, because the
## extra bit is cheaper than the bug of a clock that wraps.
const CLOCK_MAX := 1800.0
const CLOCK_BITS := 15

## A side, which is 1 or 2, in three bits so a third side is not a change to the wire.
const TEAM_BITS := 3

## Phases, three bits: three of them and room for five more.
const PHASE_BITS := 3


static func kind_name(kind: int) -> String:
	var names := Kind.keys()
	return String(names[kind]) if kind >= 0 and kind < names.size() else "?"


static func ask_name(ask: int) -> String:
	var names := Ask.keys()
	return String(names[ask]) if ask >= 0 and ask < names.size() else "?"


# The round


# Chat

## A chat line's own field widths. Wider than the rules allow, so a rule can be raised
## without the wire silently truncating what it lets through.
const CHAT_BYTES := 200
const CHAT_CHANNEL_BYTES := 24
const CHAT_KEY_BYTES := 48
const CHAT_KIND_BITS := 4


## Whether every [enum GSChatMessage.Kind] fits in [constant CHAT_KIND_BITS]. gs-chat owns
## that enum, so it can grow under this game; headless_net reads this.
static func chat_kinds_fit() -> bool:
	return GSChatMessage.KIND_NAMES.size() <= (1 << CHAT_KIND_BITS)
