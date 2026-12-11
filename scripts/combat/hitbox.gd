class_name Hitbox
extends Area3D
## A damaging volume, such as a bite or a tail swipe. While `active` it hits
## every overlapping Hurtbox once; set `active` again to start a new swing.
##
## Put it on no layer and mask the hurtbox layers it should hit.

## Emitted for each hurtbox this swing damaged.
signal landed(hurtbox: Hurtbox)

## Hit points removed per hit.
@export_range(0.0, 1000.0, 0.5) var damage: float = 20.0
## Push speed (m/s) given to whoever is hit.
@export_range(0.0, 50.0, 0.1) var knockback: float = 6.0

## The attacker reported as HitData.source. Defaults to the nearest CharacterBody3D ancestor.
var source: Node3D

## Turn on for the strike frames of an attack. Each activation can hit each hurtbox once.
var active: bool = false:
	set(value):
		if value and not active:
			_already_hit.clear()
		active = value

var _already_hit: Array[Hurtbox] = []


func _ready() -> void:
	# Set in the scene; only corrected here so a misconfigured hitbox still works.
	if not monitoring:
		set_deferred("monitoring", true)
	if monitorable:
		set_deferred("monitorable", false)
	collision_layer = 0
	if source == null:
		var node := get_parent()
		while node != null and not (node is CharacterBody3D):
			node = node.get_parent()
		source = node as Node3D


func _physics_process(_delta: float) -> void:
	if not active:
		return
	for area in get_overlapping_areas():
		var hurtbox := area as Hurtbox
		if hurtbox == null or hurtbox in _already_hit or hurtbox.get_body() == source:
			continue
		_already_hit.append(hurtbox)
		var origin := source.global_position if source != null else global_position
		var hit := HitData.create(damage, source, hurtbox.global_position - origin, knockback)
		if hurtbox.take_hit(hit):
			landed.emit(hurtbox)
