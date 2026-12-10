class_name CombatHud
extends CanvasLayer
## Debug HUD for the battlefield: survivor health and state, dodge cooldown,
## director phase and stress, and how many enemies are alive.

@export var survivor: Survivor
@export var director: Director

@onready var _health_bar: ProgressBar = %HealthBar
@onready var _stress_bar: ProgressBar = %StressBar
@onready var _status: Label = %CombatStatus


func _process(_delta: float) -> void:
	_status.text = build_status_text()
	if survivor != null:
		_health_bar.max_value = survivor.health.max_health
		_health_bar.value = survivor.health.current
	if director != null:
		_stress_bar.value = director.stress


## The text shown in the status label (also used by the smoke test).
func build_status_text() -> String:
	var lines: PackedStringArray = []
	if survivor != null:
		lines.append("Health: %d / %d" % [ceili(survivor.health.current), int(survivor.health.max_health)])
		var state := survivor.get_state_name()
		if survivor.is_downed() and survivor.bleed_out_time > 0.0:
			state += " (bleed-out %.0f s)" % survivor.get_bleed_out_left()
		elif survivor.is_invulnerable():
			state += " (invulnerable)"
		lines.append("State: %s" % state)
		var cooldown := survivor.get_dodge_cooldown_left()
		lines.append("Dodge: %s" % ("ready" if cooldown <= 0.0 else "%.1f s" % cooldown))
	if director != null:
		lines.append("Director: %s (%.0f s)%s" % [director.get_phase_name(), director.get_phase_time(),
				"" if director.active else " [off]"])
		lines.append("Stress: %.0f / 100" % director.stress)
		lines.append("Enemies alive: %d" % director.alive_enemy_count())
	return "\n".join(lines)
