class_name Layers
extends RefCounted
## Names for the physics collision layers (also named in project.godot).
##
## Godot stores layers as bits: layer 1 is the value 1, layer 2 is 2, layer 3
## is 4 and layer 4 is 8. A body's "layer" says what it IS; its "mask" says
## what it can hit. Use these names instead of bare numbers.

## Layer 1: the ground (also the default layer for houses, fences, signs...).
const TERRAIN: int = 1
## Layer 2: timber pieces the player built.
const PIECES: int = 2
## Layer 3: the ox cart.
const CART: int = 4
## Layer 4: the player.
const PLAYER: int = 8

## What each kind of body can hit.
const MASK_PIECES: int = TERRAIN | PIECES | CART | PLAYER
const MASK_CART: int = TERRAIN | PIECES
const MASK_PLAYER: int = TERRAIN | PIECES | CART
