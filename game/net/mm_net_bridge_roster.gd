extends "mm_net_bridge_entities.gd"


## Somebody the world drives itself: a stand-in, or a test's player.
# The same entity a peer gets with a peer id of zero; it only lacks a socket.


## Everything in the world, to one peer, once its own copy exists.
# On READY, not connect: signon finishes and then the client builds its scene, so earlier messages hit a node that does not exist.


