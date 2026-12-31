extends "mm_net_bridge_state.gd"


## A toy's behaviour and identity under [param parent], registered under [param net_id] (0 allocates one). Null when refused.
# The behaviour goes before the identity, which collects behaviours in its `_ready`.


## Client: TOYS. A mirror for every id at once, whether this end has built that map or not.
# gs-net stops reading a snapshot at the first entity it does not know, so a client without the map would freeze every player listed after the toys.


