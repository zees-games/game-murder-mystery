extends "mm_net_bridge_roster.gd"


## The map, which on a client is a document it builds exactly as the server did.
# Refused with a line, never half built: a client a format behind answers no map and a WARN, not a map with holes.


## Who owns a mirrored player on this client: this client if it is its own player, the server's 0 otherwise.
# Never the local peer for anybody else, or this client would predict a person whose keys it never had.


## The local player's mirror, claimed if it arrived before HELLO said whose it was.
# Belt and braces: a JOIN before HELLO would leave the local player unpredicted for the session ([method _apply_join]).


