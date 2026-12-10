class_name Hurtbox
extends Area3D
## The part of a body that can be hit. Hitboxes and hitscan weapons call
## take_hit(); the hurtbox forwards the damage to its Health and reports the
## result so the owner can react (stagger, knockback, retaliate).
##
## Put it on the PLAYER_HURTBOX, ENEMY_HURTBOX or ALLY_HURTBOX layer with an
## empty mask: it is only ever detected, never detects.

## Emitted when a hit removed hit points. Blocked hits (i-frames, dead) are not reported.
signal hit_received(hit: HitData, applied: float)

## The Health this hurtbox damages. Defaults to a sibling node named "Health".
@export var health: Health


func _ready() -> void:
	# Set in the scene; only corrected here so a misconfigured hurtbox still works.
	if monitoring:
		set_deferred("monitoring", false)
	if not monitorable:
		set_deferred("monitorable", true)
	collision_mask = 0
	if health == null:
		health = get_parent().get_node_or_null("Health") as Health
	assert(health != null, "Hurtbox '%s' needs a Health (export or sibling named Health)." % get_path())


## Applies a hit. Returns true if any damage landed.
func take_hit(hit: HitData) -> bool:
	var applied := health.apply_damage(hit.damage, hit)
	if applied <= 0.0:
		return false
	hit_received.emit(hit, applied)
	return true


## The body this hurtbox belongs to (its parent).
func get_body() -> Node3D:
	return get_parent() as Node3D
