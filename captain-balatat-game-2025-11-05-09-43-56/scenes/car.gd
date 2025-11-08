extends RigidBody2D

signal jump_scored(score : int)
signal jump_landed()
signal backflip_performed(multi : int)

const PARTICLES_BANG := preload("res://particles/bang.tscn")
const ORDER_SCENE := preload("res://scenes/Order.tscn") # Make sure this path is correct!

@export var TORQUE := 700.0
@export var AUTO_ADVANCE := false
@export var ENABLE_USER := true
@export var MUTE := false

var current_order: RigidBody2D = null
var crash_position := Vector2.ZERO # <-- NEW: To store where we crashed

var _pitch := 0.0
var _air_time := 0.0
var _air_score := 0
var _backflip := false
var _backflip_multi := 1

@onready var pin_rear: PinJoint2D = $PinJointRear
@onready var pin_front: PinJoint2D = $PinJointFront
@onready var mark_rear: Marker2D = $PinJointRear/Marker2D
@onready var mark_front: Marker2D = $PinJointFront/Marker2D
@onready var wheel_rear: RigidBody2D = $PinJointRear/WheelRear
@onready var wheel_front: RigidBody2D = $PinJointFront/WheelFront
@onready var head: RigidBody2D = $Head
@onready var audio_engine: AudioStreamPlayer = $AudioEngine
@onready var particle_nitrous: GPUParticles2D = $ParticleNitrous
@onready var body_head_limit: StaticBody2D = $BodyHeadLimit

# --- @onready vars for mission ---
@onready var order_spawn_point: Marker2D = $OrderSpawnPoint
@onready var shield_sprite: Sprite2D = $ShieldSprite
@onready var vehicle_sprite: Sprite2D = $Vehicle
@onready var head_sprite: Sprite2D = $Head/Head
@onready var revive_timer: Timer = $ReviveTimer # <-- NEW

func _ready() -> void:
	# Connect to the global game state signals
	GameState.order_picked_up.connect(_on_order_picked_up)
	GameState.order_dropped.connect(_on_order_dropped)
	GameState.order_delivered.connect(_on_order_delivered)
	GameState.shield_activated.connect(_on_shield_activated)
	GameState.shield_deactivated.connect(_on_shield_deactivated)
	revive_timer.timeout.connect(_revive_player) # <-- NEW

func _physics_process(delta: float) -> void:
	if _pitch > 0:
		_pitch -= delta
	else:
		_pitch += delta
	_pitch += Input.get_action_strength(&"speed_up") * delta * 1.5
	_pitch -= Input.get_action_strength(&"speed_down") * delta * 1.5
	_pitch = clampf(_pitch, -1, 1)
	if MUTE:
		audio_engine.stop()
	audio_engine.pitch_scale = absf(_pitch) + 1.0
	
	# Score por saltos
	if not freeze and wheel_rear.get_contact_count() == 0 and wheel_front.get_contact_count() == 0:
		_air_time += delta
		if _air_time >= 0.5:
			_air_score += 50
			_air_time -= 0.5
			jump_scored.emit(_air_score)
	elif not freeze and _air_time > 0:
		jump_landed.emit()
		Globals.score_jump += _air_score
		_air_score = 0
		_air_time = 0.0
		_backflip_multi = 1
	
	# Score por volteretas
	if rotation_degrees > 160 and rotation_degrees < 200:
		if not _backflip:
			_backflip = true
			Globals.score_backflip += 1000 * _backflip_multi
			backflip_performed.emit(_backflip_multi)
			_backflip_multi += 1
	else:
		_backflip = false
	
	if AUTO_ADVANCE:
		wheel_rear.apply_torque_impulse(250)
		wheel_front.apply_torque_impulse(250)
	
	if ENABLE_USER:
		wheel_rear.apply_torque_impulse(TORQUE * Input.get_action_strength(&"speed_up"))
		wheel_front.apply_torque_impulse(TORQUE * Input.get_action_strength(&"speed_up"))
		wheel_rear.apply_torque_impulse(-TORQUE * Input.get_action_strength(&"speed_down"))
		wheel_front.apply_torque_impulse(-TORQUE * Input.get_action_strength(&"speed_down"))
		
		apply_torque_impulse(-1000.0 * Input.get_action_strength(&"turn_left"))
		apply_torque_impulse(1000.0 * Input.get_action_strength(&"turn_right"))
		
		wheel_rear.lock_rotation = Input.is_action_pressed(&"brake")
		wheel_front.lock_rotation = Input.is_action_pressed(&"brake")
		
		if Input.is_action_pressed(&"nitro"):
			if Globals.nitro > 0:
				Globals.nitro -= delta
				particle_nitrous.emitting = true
				var dir := pin_rear.global_position - mark_rear.global_position
				wheel_rear.apply_central_force(dir * 150)
				dir = pin_front.global_position - mark_front.global_position
				wheel_front.apply_central_force(dir * 150)
			else:
				particle_nitrous.emitting = false
		else:
			particle_nitrous.emitting = false


# --- THIS FUNCTION IS COMPLETELY REPLACED ---
func _on_head_body_entered(body: Node) -> void:
	# This function is called on a crash.
	# We will FREEZE the player first, then check if we should revive.
	
	print("PLAYER DIED: Head hit node named '", body.name, "' of type '", body.get_class(), "'")
	
	if body == body_head_limit:
		return
	
	# 1. FREEZE THE PLAYER (THIS IS THE "DEATH")
	set_deferred(&"freeze", true)
	wheel_front.set_deferred(&"freeze", true)
	wheel_rear.set_deferred(&"freeze", true)
	head.set_deferred(&"freeze", true)
	audio_engine.stop()

	# --- MODIFIED: We only freeze the 'body' if it's NOT the terrain ---
	if body is PhysicsBody2D and not body.is_in_group("terrain"):
		body.set_deferred(&"freeze", true)
	# ----------------------------------

	# 2. CHECK FOR SHIELD
	if GameState.shield_active:
		# --- REVIVE LOGIC ---
		print("SHIELD USED! Reviving in 1 second...")
		GameState.shield_active = false
		GameState.shield_timer = 0
		GameState.shield_deactivated.emit()
		
		# Destroy the obstacle if it's not terrain
		if body is RigidBody2D and not body.is_in_group("terrain"):
			body.queue_free()
		
		# Store where we crashed
		crash_position = global_position 
		
		# Start the revive timer
		revive_timer.start(1.0) # 1 second delay
	
	else:
		# --- GAME OVER LOGIC ---
		# NO SHIELD. This is the real game over.
		print("NO SHIELD. Game Over.")
		Globals.game_over.emit()
# ---------------------------------------------


func _on_head_collided(globalpos: Vector2) -> void:
	if GameState.shield_active: return
	
	if has_meta(&"bang"):
		return
	set_meta(&"bang", true)
	var bang = PARTICLES_BANG.instantiate()
	add_child(bang)
	bang.global_position = globalpos


func _on_area_items_area_entered(area: Area2D) -> void:
	if not area.has_meta(&"type"):
		return
	if area.get_meta(&"type") == "nitro":
		Globals.nitro += 1.5
		area.get_parent().queue_free()
	if area.get_meta(&"type") == "coin":
		Globals.score_coins += 50
		area.get_parent().on_grab()

# --- ADD THIS NEW FUNCTION AT THE END ---
func _revive_player():
	print("REVIVING PLAYER.")
	# Define revive position (200px above crash)
	var revive_pos = crash_position - Vector2(0, 200)

	# UN-FREEZE all bodies
	set_deferred("freeze", false)
	wheel_front.set_deferred("freeze", false)
	wheel_rear.set_deferred("freeze", false)
	head.set_deferred("freeze", false)

	# Reset physics state for main body
	# We use set_deferred to safely change physics properties
	set_deferred("global_position", revive_pos)
	set_deferred("rotation", 0.0)
	set_deferred("linear_velocity", Vector2.ZERO)
	set_deferred("angular_velocity", 0.0)
	
	# Reset physics state for other bodies
	wheel_rear.set_deferred("linear_velocity", Vector2.ZERO)
	wheel_rear.set_deferred("angular_velocity", 0.0)
	wheel_front.set_deferred("linear_velocity", Vector2.ZERO)
	wheel_front.set_deferred("angular_velocity", 0.0)
	head.set_deferred("linear_velocity", Vector2.ZERO)
	head.set_deferred("angular_velocity", 0.0)
	head.set_deferred("rotation", 0.0)
# ---------------------------------------------

# --- MISSION FUNCTIONS (These are unchanged) ---

func _on_order_picked_up():
	GameState.has_order = true
	
	# Spawn the order and place it on the platform
	current_order = ORDER_SCENE.instantiate()
	get_parent().add_child(current_order) # Spawn in the main world
	
	# Set its position to the spawn marker
	current_order.global_position = order_spawn_point.global_position

func _on_order_dropped():
	GameState.has_order = false
	# The order frees itself, so we just forget about it
	current_order = null

func _on_order_delivered():
	GameState.has_order = false
	
	# Emit signal to activate shield
	GameState.shield_active = true
	GameState.shield_timer = 30.0 # 30 seconds
	GameState.shield_activated.emit()
	
	# If we still have the order, free it
	if current_order:
		current_order.queue_free()
	
	current_order = null

func _on_shield_activated():
	if shield_sprite:
		shield_sprite.visible = true
	vehicle_sprite.modulate = Color(0.831, 0.918, 1.0, 1.0) # Light blue
	head_sprite.modulate = Color(0.831, 0.918, 1.0, 1.0)

func _on_shield_deactivated():
	if shield_sprite:
		shield_sprite.visible = false
	vehicle_sprite.modulate = Color(1.0, 1.0, 1.0) # Default white
	head_sprite.modulate = Color(1.0, 1.0, 1.0)
