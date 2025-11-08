extends RigidBody2D

func _on_ground_detector_body_entered(body):
	# Check if the body is the terrain (we set this group up in a later step)
	if body.is_in_group("terrain"):
		if GameState.has_order: # Only trigger if we had an active order
			GameState.order_dropped.emit()
			queue_free() # The order is lost
