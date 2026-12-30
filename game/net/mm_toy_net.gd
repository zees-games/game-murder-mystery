extends GSNetBehaviour

## One of the map's toys on the wire (gs-props' [GSPropBody]): its pose, whether it is on, and a use count.
## The server's physics is never predicted; the client's toy is frozen and posed. Toys pair by index in map
## order, and a count (8 bits, wraps) rather than an event means a lost packet costs only a late sound.

const MmSeatWire := preload("mm_seat_wire.gd")

var toy: GSPropBody = null

var net_position: Vector3 = Vector3.ZERO
var net_rotation: Quaternion = Quaternion.IDENTITY
var net_on: bool = false
var net_count: int = 0


func _register_net_vars() -> void:
	replicate(&"net_position", GSNetVar.Type.VECTOR3_POSITION).interpolated()
	# Nine bits an element, under a degree: nobody lines a ball up to a degree.
	replicate(&"net_rotation", GSNetVar.Type.QUATERNION).bits(9).interpolated()
	replicate(&"net_on", GSNetVar.Type.BOOL)
	replicate(&"net_count", GSNetVar.Type.UINT).bits(8)


## The toy's state into the replicated fields, once on registration; every tick after that is the bridge's one call.
func pull() -> void:
	MmSeatWire.on_body_registered(self)


func _net_state_applied(_tick: int) -> void:
	_seen = true
	_draw()


## Every frame between snapshots, or a ball steps at the snapshot rate.
func _net_interpolated(_tick: int) -> void:
	_draw()


## Whether a state has arrived: before one the fields are zero, and a toy posed from them would
## jump to the world's origin.
var _seen: bool = false


func _draw() -> void:
	if not _seen or toy == null or not is_instance_valid(toy) or (identity != null and identity.is_authoritative):
		return
	toy.show_state(net_position, net_rotation, net_on, net_count)
