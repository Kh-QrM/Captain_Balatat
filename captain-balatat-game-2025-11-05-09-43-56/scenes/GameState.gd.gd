extends Node

# Tracks the mission and shield status
var has_order: bool = false
var shield_active: bool = false
var shield_timer: float = 0.0

# Signals to communicate between all your nodes
signal order_picked_up
signal order_dropped
signal order_delivered
signal shield_activated
signal shield_deactivated

func _process(delta: float) -> void:
	if shield_active:
		shield_timer -= delta
		if shield_timer <= 0:
			shield_active = false
			shield_deactivated.emit()
