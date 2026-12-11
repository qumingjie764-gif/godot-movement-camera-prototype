class_name HitData
extends RefCounted
## One hit: how much damage, who dealt it, and which way it pushes.

## Hit points removed from the target's Health.
var damage: float = 0.0
## The body that dealt the hit (an Enemy, an AllyFighter, ...). May be null.
var source: Node = null
## Horizontal unit vector the hit pushes along (from attacker toward target).
var direction: Vector3 = Vector3.ZERO
## Push speed (m/s) given to the target if it reacts to the hit.
var knockback: float = 0.0


static func create(p_damage: float, p_source: Node = null,
		p_direction: Vector3 = Vector3.ZERO, p_knockback: float = 0.0) -> HitData:
	var hit := HitData.new()
	hit.damage = p_damage
	hit.source = p_source
	var flat := Vector3(p_direction.x, 0.0, p_direction.z)
	hit.direction = flat.normalized() if flat.length_squared() > 0.000001 else Vector3.ZERO
	hit.knockback = p_knockback
	return hit
