extends GSGameHud

const MmGame := preload("mm_game.gd")
const MmPlayer := preload("mm_player.gd")
const MmBindings := preload("mm_bindings.gd")
const MmController := preload("mm_controller.gd")
const MmTouch := preload("mm_touch.gd")

## What a player needs on screen: the clock, how many are alive, this player's own role (roles
## are secret, so only `game.team_of(player)`, the ROLE sent to this player alone), what they
## hold and when it is ready. The clock and door prompt are gs-ui glance pieces; hints read the bindings.

## The disc's colours, by what the player is.
const MURDERER_COLOUR := Color(0.78, 0.12, 0.12)
const MmWeaponIcons := preload("mm_weapon_icons.gd")
const GUNNER_COLOUR := Color(0.20, 0.45, 0.90)
const BYSTANDER_COLOUR := Color(0.32, 0.62, 0.36)

## Seconds left at which the clock turns red.
const LOW_CLOCK_SEC := 10.0

## The map name's pale blue, which is also the glance pieces' highlight.
const MAP_COLOUR := Color(0.80, 0.88, 0.98)


## This game's accent over whichever theme the player picked in the menu (its highlight and
## the plates' edge). The plates, the words and their outline are the theme's, dark by default,
## so a light or high-contrast theme can change them. Static so a render tool can use it.
static func piece_theme() -> Theme:
	var t := Theme.new()
	var type := GSHudPiece.THEME_TYPE
	t.set_color(&"plate_edge", type, Color(MAP_COLOUR, 0.3))
	t.set_color(&"highlight", type, MAP_COLOUR)
	return t


func _hud_theme() -> Theme:
	return piece_theme()


var _icons: GSWeaponIconStyle = MmWeaponIcons.shared
var _platform_class: Script = GSPlatform
var game: MmGame = null
var player: MmPlayer = null

## `func(action: StringName) -> String`: the key an action is on, from the bindings.
var key_fn: Callable = Callable()

## The clock, everybody alive and the murderers left either side of it, and the caption and map
## name under it.
var strip: GSScoreStrip = null
## "Open the pantry door" with the use key drawn as a key, while one is in reach.
var prompt: GSKeyPrompt = null
var _hints: Label = null
var _disc: Panel = null
var _disc_label: Label = null
var _as: Label = null
var _lock: Label = null
## The weapon or gun in hand as a sprite over the disc; hidden when it has none.
var weapon_icon: GSWeaponIconPlate = null
## The gun's or the weapon's readiness, under the disc's words.
var _meter_back: ColorRect = null
var _meter_fill: ColorRect = null
var _meter_label: Label = null
## The colour the disc was last drawn in, so a style is built only when it changes.
var _disc_colour: Color = Color(0, 0, 0, 0)
var _crosshair: GSCrosshair = null


func bind(p_game: MmGame, p_player: MmPlayer) -> void:
	game = p_game
	player = p_player

	if _root == null:
		_build()


func _build() -> void:
	_build_screen()

	_build_blind()

	# The glance pieces read their colours from the theme on the type GSHudPiece; set on
	# the root, every piece under it inherits them. See [method piece_theme].
	_root.theme = piece_theme()
	_follow()

	# Top centre, full width because the strip centres itself on its own middle. Its plates
	# span 388 pixels round the middle, clear of the key hints top left at 1280 x 720.
	strip = GSScoreStrip.new()
	strip.name = "Clock"
	strip.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	strip.offset_top = 14.0
	strip.offset_bottom = 94.0
	_root.add_child(strip)

	# Top left: the keys this side has, as the player has them bound.
	_hints = _label(15)
	_hints.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_hints.offset_left = 22.0
	_hints.offset_top = 18.0
	_hints.offset_right = 420.0
	_hints.offset_bottom = 260.0

	_shout = _label(40)
	_shout.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_shout.offset_top = 170.0
	_shout.offset_bottom = 240.0
	_shout.offset_left = -600.0
	_shout.offset_right = 600.0
	_shout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shout.add_theme_color_override("font_color", Color(0.99, 0.86, 0.40))
	if MmTouch.wanted():
		# The desktop band sits across the DRAW button on a phone; this one ends above the highest button.
		_shout.add_theme_font_size_override("font_size", MmTouch.SHOUT_FONT)
		_shout.offset_top = MmTouch.SHOUT_TOP
		_shout.offset_bottom = MmTouch.SHOUT_BOTTOM
		_shout.offset_left = -MmTouch.SHOUT_HALF_WIDTH
		_shout.offset_right = MmTouch.SHOUT_HALF_WIDTH
		_shout.clip_text = true

	_build_status()

	watching_label = _label(20)
	watching_label.name = "Watching"
	watching_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	watching_label.offset_left = -520.0
	watching_label.offset_right = 520.0
	watching_label.offset_top = -140.0
	watching_label.offset_bottom = -104.0
	watching_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	watching_label.add_theme_color_override("font_color", Color(0.80, 0.90, 1.0))

	# What the use key would do, under the crosshair while a door is in reach.
	prompt = GSKeyPrompt.new()
	prompt.name = "DoorPrompt"
	prompt.font_size = 15
	prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	prompt.offset_left = -240.0
	prompt.offset_right = 240.0
	prompt.offset_top = 14.0
	prompt.offset_bottom = 46.0
	prompt.visible = false
	_root.add_child(prompt)

	_build_crosshair()


func _build_status() -> void:
	# Bottom left, above the chat box: a disc in the role's colour with a letter on it.
	_disc = Panel.new()
	_disc.name = "Disc"
	_disc.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_disc.offset_left = 22.0
	_disc.offset_right = 102.0
	_disc.offset_top = -300.0
	_disc.offset_bottom = -220.0
	_disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_disc)

	_disc_label = Label.new()
	_disc_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_disc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_disc_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_disc_label.add_theme_font_size_override("font_size", 26)
	_disc_label.add_theme_color_override("font_color", Color.WHITE)
	_disc_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_disc_label.add_theme_constant_override("outline_size", 4)
	_disc.add_child(_disc_label)

	weapon_icon = GSWeaponIconPlate.new()
	weapon_icon.name = "WeaponIcon"
	weapon_icon.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	weapon_icon.offset_left = -8.0
	weapon_icon.offset_right = 142.0
	weapon_icon.offset_top = -374.0
	weapon_icon.offset_bottom = -300.0
	weapon_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(weapon_icon)

	_as = _label(17)
	_as.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_as.offset_left = 112.0
	_as.offset_right = 600.0
	_as.offset_top = -296.0
	_as.offset_bottom = -266.0

	_lock = _label(15)
	_lock.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_lock.offset_left = 112.0
	_lock.offset_right = 600.0
	_lock.offset_top = -264.0
	_lock.offset_bottom = -240.0
	_lock.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))

	# How long until the gun or the weapon is ready again, under the disc's words.
	_meter_back = _bar(Color(0.0, 0.0, 0.0, 0.45))
	_meter_fill = _bar(Color(0.95, 0.80, 0.30, 0.95))
	_meter_label = _label(15)
	_meter_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_meter_label.offset_left = 322.0
	_meter_label.offset_right = 620.0
	_meter_label.offset_top = -241.0
	_meter_label.offset_bottom = -219.0

	if MmTouch.wanted():
		# Drop the role block below the shout band: on a phone it would sit under the shout's left end.
		for control: Control in [_disc, weapon_icon, _as, _lock, _meter_back, _meter_fill, _meter_label]:
			control.offset_top += MmTouch.ROLE_DROP
			control.offset_bottom += MmTouch.ROLE_DROP


func _build_crosshair() -> void:
	# A dot, as before: no arms, no outline, no spread.
	_crosshair = dot_crosshair(func() -> bool: return player != null and player.is_alive())
	_root.add_child(_crosshair)


func _bar(colour: Color) -> ColorRect:
	return _bar_at(colour, Control.PRESET_BOTTOM_LEFT, 112.0, -234.0, 312.0, -226.0)


## The role arrived or the round ended: redraw the disc now rather than at the next frame's
## colour check.
func role_changed() -> void:
	_disc_colour = Color(0, 0, 0, 0)


## What this player is: &"murderer", &"gunner", &"bystander", or &"" while not in a round.
func role_of() -> StringName:
	if player == null or not is_instance_valid(player) or game == null or game.phase == MmGame.Phase.IDLE:
		return &""
	var side := game.team_of(player.player_id)
	if side == MmGame.MURDERERS:
		return &"murderer"
	if side == MmGame.BYSTANDERS:
		return &"gunner" if player.has_gun else &"bystander"
	return &""


## The prompt of toy [param index], empty when it or its box was freed after it was aimed at.
## Variant, as a typed Object parameter refuses a freed argument before the body runs.
static func toy_words(toys: Variant, index: int) -> String:
	var aimed: Variant = (toys as Object).call("toy", index) if is_instance_valid(toys) else null
	return (aimed as Object).call("prompt") if is_instance_valid(aimed) else ""


func _key(action: StringName) -> String:
	return str(key_fn.call(action)) if key_fn.is_valid() else String(action)


func is_blind() -> bool:
	return player != null and is_instance_valid(player) and player.blinded
