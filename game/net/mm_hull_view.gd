extends GSSimNetHullView

## Where every other player stood on a mover's screen, for `mp_solidplayers_unlag`: this game's wiring of gs-player-controller's [GSPlayerHullView] (the ring, the resolve rule and the client's fill live there; its docs/collision.md "Sharing the view"). Opt-in: players are non-solid by default, so none of this runs until an operator sets both `mp_solidplayers 1` and `mp_solidplayers_unlag 1`.
## A command names how far behind its tick the sender drew the others and the snapshot pair it drew between ([MmNetCommand.hull_lag_q], `hull_back`, `hull_span`, kept per player as `MmPlayerNet.last_hull_*`). The server answers from its per-tick ring of feet, the client from the interpolator's samples of the same two ticks, so the hull a bump meets is the same one on both. This is the movement half only: a stab and a shot are still judged by `MmGame.unlag_tick_for` against the game's own trail.
## The bodies it moves are `MmGame.players` (each has its `SolidHull` from `GSPlayerBodyRules.apply_hull`). A stand-in or a player with no command sends no view and its step runs against the present.

const MmNetCommand := preload("mm_net_command.gd")
const MmPlayerNet := preload("mm_player_net.gd")

## The shared view: `counts`, `capacity` and `rewind` are read off it.
var view := GSPlayerHullView.new()

var _game: Object = null
var _net: GSNetManager = null
## The bridge's behaviours by session id, shared by reference.
var _behaviours: Dictionary = {}
var _wire_var: GSNetVar = null


func _init(game: Object, net: GSNetManager, behaviours: Dictionary) -> void:
	_game = game
	_net = net
	_behaviours = behaviours
	view.is_server = net.is_server
	view.snap_fn = _snap
	# What a mover's command named and the feet a client drew are read in GameSpice Sim, so `view_fn` and `client_fn` stay
	# unset; a subclass that declares `_view_of(mover)` or `_drawn_feet(other, older, span, render)` is asked instead.
