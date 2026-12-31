extends GSNetBehaviour

## One of the map's toys on the wire (gs-props' [GSPropBody]): its pose, whether it is on, and a use count.
## The server's physics is never predicted; the client's toy is frozen and posed. Toys pair by index in map
## order, and a count (8 bits, wraps) rather than an event means a lost packet costs only a late sound.

var toy: GSPropBody = null

var net_position: Vector3 = Vector3.ZERO
var net_rotation: Quaternion = Quaternion.IDENTITY
var net_on: bool = false
var net_count: int = 0


## Whether a state has arrived: before one the fields are zero, and a toy posed from them would
## jump to the world's origin.
var _seen: bool = false
