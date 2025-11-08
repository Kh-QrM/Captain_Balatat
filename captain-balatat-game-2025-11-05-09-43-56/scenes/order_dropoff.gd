extends Area2D

func _on_body_entered(body):
	# Check if body is the player
	if body.is_in_group("player") and GameState.has_order:
		GameState.order_delivered.emit()
		queue_free() # Can only be used once
