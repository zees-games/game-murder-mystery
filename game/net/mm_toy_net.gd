extends GSNetBehaviour

## One of the map's toys on the wire (gs-props' [GSPropBody]): its pose, whether it is on, and a use count.
## The server's physics is never predicted; the client's toy is frozen and posed. Toys pair by index in map
## order, and a count (8 bits, wraps) rather than an event means a lost packet costs only a late sound.

var toy: GSPropBody = null

var net_position: Vector3 = Vector3.ZERO
var net_rotation: Quaternion = Quaternion.IDENTITY
var net_on: bool = false
var net_count: int = 0


var _body_mirror := GSSimBodyMirror.new()


func _register_net_vars() -> void:
	_body_mirror.bind(self, "mm_toy_net.gd", "toy")
	replicate(&"net_position", GSNetVar.Type.VECTOR3_POSITION).interpolated()
	# Nine bits an element, under a degree: nobody lines a ball up to a degree.
	replicate(&"net_rotation", GSNetVar.Type.QUATERNION).bits(9).interpolated()
	replicate(&"net_on", GSNetVar.Type.BOOL)
	replicate(&"net_count", GSNetVar.Type.UINT).bits(8)


## Whether a state has arrived: before one the fields are zero, and a toy posed from them would
## jump to the world's origin.
var _seen: bool = false
