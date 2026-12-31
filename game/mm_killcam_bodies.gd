extends RefCounted

## MmPlayer hooks for gs-replay's [GSKillcamHost]: how a drawn body is read and posed. Reading and posing are
## native ([GSSimMmKillcamBody]).

const MmPlayer := preload("mm_player.gd")

const SKIP_ACTIONS: PackedStringArray = ["gs_fps_jump", "mm_attack", "ui_cancel"]


## Gives [param host] the skip keys and the body hooks, over the players of [param client].
static func configure(host: GSKillcamHost, client: Node) -> void:
	host.log_channel = "mm.killcam"
	host.skip_actions = SKIP_ACTIONS
	host.skip_hint = "Jump or Attack to skip"
	host.restore_body_fn = restore_body
	var native: RefCounted = GSNativeHooks.make(&"GSSimMmKillcamBody", "Murder Mystery's killcam bodies")
	if native == null:
		return
	native.set(&"client", client)
	# A Callable does not keep a RefCounted alive.
	host.set_meta(&"mm_bodies", native)
	host.players_fn = Callable(native, &"every")
	host.player_for_fn = Callable(native, &"player_for")
	host.id_of_fn = Callable(native, &"id_of")
	host.state_fn = Callable(native, &"state_of")
	host.place_body_fn = Callable(native, &"place_body")


static func restore_body(p: MmPlayer, saved: Array) -> void:
	if p.figure != null:
		p.figure.visible = bool(saved[0])
