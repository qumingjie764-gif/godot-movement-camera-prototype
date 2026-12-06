extends CanvasLayer
## On-screen help text and a live status line.

@export var player: Player
@export var camera_rig: CameraRig

@onready var _status: Label = %StatusLabel


func _process(_delta: float) -> void:
	if player == null or player.profile == null:
		return
	var state := "sprinting" if player.is_sprinting() else "walking"
	var text := "Profile: %s\nSpeed: %.1f m/s (%s)" % [
		player.profile.display_name, player.get_horizontal_speed(), state]
	if camera_rig != null:
		text += "\nCamera distance: %.1f m" % camera_rig.get_actual_distance()
	_status.text = text
