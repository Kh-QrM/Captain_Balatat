extends Area2D

func _on_body_entered(body):
	# Check if the body is the player (we'll set this group up in Step 3)
	if body.is_in_group("player") and not GameState.has_order:
		GameState.order_picked_up.emit()
		queue_free() # Can only be picked up once
