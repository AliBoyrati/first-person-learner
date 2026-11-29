class_name Timber
extends RefCounted
## Material constants for structural softwood, strength class C24.
##
## Source: EN 338:2016 "Structural timber - Strength classes", table 1
## (C24 softwood, e.g. spruce/pine/fir). All values are SI.
##
## Note: EN 338 gives *characteristic* (5th percentile) strength, so f_m_k is
## a value that 95 % of pieces exceed. Real design divides it by safety factors
## (see StructureSolver.DESIGN_FACTOR). The game "breaks" a member at the
## characteristic value, which is already a little conservative for a mean piece.

## Characteristic bending strength f_m,k of C24, in Pa (N/m^2). EN 338: 24 MPa.
const F_M_K: float = 24.0e6

## Mean modulus of elasticity parallel to grain E_0,mean of C24, in Pa.
## EN 338: 11 GPa. Used for deflection.
const E0_MEAN: float = 11.0e9

## Mean density rho_mean of C24, in kg/m^3. EN 338: 420 kg/m^3.
const DENSITY_MEAN: float = 420.0

## Gravitational acceleration, m/s^2.
const GRAVITY: float = 9.81
