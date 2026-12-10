class_name Layers
## Physics layer bit values shared by the combat scripts. The names match
## [layer_names] in project.godot (layer N has the value 1 << (N - 1)).

const WORLD: int = 1 << 0
const PLAYER: int = 1 << 1
const ENEMY: int = 1 << 2
const ALLY: int = 1 << 3
const PLAYER_HURTBOX: int = 1 << 4
const ENEMY_HURTBOX: int = 1 << 5
const ALLY_HURTBOX: int = 1 << 6
const TRIGGER: int = 1 << 7
