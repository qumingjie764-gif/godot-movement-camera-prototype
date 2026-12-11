class_name Health
extends Node
## Reusable hit-point component. Add it as a child of anything that can be hurt
## and point a Hurtbox at it.
##
## Damage is ignored while `invulnerable` is true (the owner sets this for dodge
## i-frames) and once the health has reached zero.

## Emitted when damage actually lands. `amount` is the hit points removed.
signal damaged(amount: float, hit: HitData)
## Emitted once when the health reaches zero.
signal died
## Emitted after heal() or revive() restores hit points.
signal healed(amount: float)
## Emitted whenever `current` changes, for HUDs.
signal health_changed(current: float, maximum: float)

## Full hit points. Lowering it below the current value lowers the current value too.
@export_range(1.0, 10000.0, 1.0) var max_health: float = 100.0:
	set(value):
		max_health = value
		current = minf(current, max_health)

## While true, apply_damage() does nothing. The owner sets it (for example during dodge i-frames).
var invulnerable: bool = false

## Current hit points, between 0 and max_health.
var current: float = 100.0


func _ready() -> void:
	reset()


## Restores full health and clears the dead state.
func reset() -> void:
	current = max_health
	health_changed.emit(current, max_health)


func is_dead() -> bool:
	return current <= 0.0


## 0..1 fraction of max_health left.
func get_fraction() -> float:
	return current / max_health


## Removes hit points. Returns the amount removed: 0 when the damage was blocked
## (invulnerable, already dead, or a non-positive amount).
func apply_damage(amount: float, hit: HitData = null) -> float:
	if amount <= 0.0 or invulnerable or is_dead():
		return 0.0
	var applied := minf(amount, current)
	current -= applied
	health_changed.emit(current, max_health)
	damaged.emit(applied, hit)
	if is_dead():
		died.emit()
	return applied


## Adds hit points to a living owner. Returns the amount added.
func heal(amount: float) -> float:
	if amount <= 0.0 or is_dead():
		return 0.0
	var added := minf(amount, max_health - current)
	if added <= 0.0:
		return 0.0
	current += added
	health_changed.emit(current, max_health)
	healed.emit(added)
	return added


## Brings a dead owner back with `fraction` of max_health.
func revive(fraction: float) -> void:
	if not is_dead():
		return
	current = maxf(1.0, max_health * clampf(fraction, 0.0, 1.0))
	health_changed.emit(current, max_health)
	healed.emit(current)
