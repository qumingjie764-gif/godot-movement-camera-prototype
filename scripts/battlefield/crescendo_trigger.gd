class_name CrescendoTrigger
extends Area3D
## A noisy prop (think car alarm). When a survivor touches it, it makes a noise
## loud enough for the Director to start a crescendo and for nearby enemies to
## come and look. The alarm light blinks while it sounds.

signal triggered

## Radius of the noise (m). The Director treats noises at least its crescendo_loudness wide as a crescendo.
@export_range(1.0, 500.0, 1.0) var noise_radius: float = 60.0
## Only go off once.
@export var one_shot: bool = true
## How long the alarm light blinks (s).
@export_range(0.0, 120.0, 0.5) var alarm_duration: float = 12.0
## Optional light to blink while the alarm sounds.
@export var alarm_light: Light3D

var _fired: bool = false
var _alarm_left: float = 0.0


func _ready() -> void:
	monitorable = false
	body_entered.connect(_on_body_entered)
	if alarm_light != null:
		alarm_light.visible = false


func _process(delta: float) -> void:
	if alarm_light == null or _alarm_left <= 0.0:
		return
	_alarm_left -= delta
	alarm_light.visible = _alarm_left > 0.0 and fmod(_alarm_left, 0.5) > 0.25


## Sets the alarm off. Returns false if it is one-shot and already went off.
func trigger() -> bool:
	if one_shot and _fired:
		return false
	_fired = true
	_alarm_left = alarm_duration
	NoiseBus.emit(get_tree(), global_position, noise_radius, self)
	triggered.emit()
	return true


func has_fired() -> bool:
	return _fired


func _on_body_entered(body: Node3D) -> void:
	if body is Survivor:
		# Deferred: the crescendo spawns enemies, and physics objects cannot be
		# added from inside a physics callback.
		trigger.call_deferred()
