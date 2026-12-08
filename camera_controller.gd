extends Camera2D

enum CameraState {
	IDLE,
	MANUAL_DRAG,
	PINCH_ZOOM,
	INERTIA,
	AUTO_TWEEN
}

@export var min_zoom_margin := 0.95
@export var max_zoom := 3.0
@export var inertia_friction := 5.0
@export var deadzone := 12.0
@export var drag_sensitivity := 1.0

var current_state: CameraState = CameraState.IDLE
var is_ui_open: bool = false

var territory_center := Vector2(576, 324)
var half_width := 474.0
var half_height := 244.0

var min_zoom := 1.154
var safe_area_zoom := 2.543

# Rhombus vertices in World coordinate space
var rhombus_polygon := PackedVector2Array([
	Vector2(576, 80),   # Top
	Vector2(1050, 324), # Right
	Vector2(576, 568),  # Bottom
	Vector2(102, 324)   # Left
])

var velocity := Vector2.ZERO
var active_touches := {} # index -> position
var pinch_initial_distance := 0.0
var pinch_initial_zoom := Vector2.ONE
var pinch_center := Vector2.ZERO

var current_tween: Tween = null
var active_target_unit: Node2D = null

var touch_start_global_pos := Vector2.ZERO
var touch_moved_exceeded := false
var touched_unit = null

# Inertia tracking history
var drag_history := [] # Array of {pos: Vector2, time: float}

func _ready():
	_update_territory_parameters()
	zoom = Vector2(min_zoom, min_zoom)
	
	var at_unit = get_node_or_null("../AT_Unit")
	if at_unit:
		global_position = at_unit.global_position
		active_target_unit = at_unit

func _process(delta):
	_clamp_camera()
	
	if current_state == CameraState.INERTIA:
		if velocity.length() > 5.0:
			global_position += velocity * delta
			velocity = velocity.lerp(Vector2.ZERO, inertia_friction * delta)
		else:
			velocity = Vector2.ZERO
			current_state = CameraState.IDLE

func _input(event):
	if is_ui_open and current_state != CameraState.AUTO_TWEEN:
		return

	if event is InputEventScreenTouch:
		if event.pressed:
			active_touches[event.index] = event.position
			if active_touches.size() == 1:
				touch_start_global_pos = event.position
				touch_moved_exceeded = false
				velocity = Vector2.ZERO
				drag_history.clear()
				if current_state == CameraState.INERTIA:
					current_state = CameraState.IDLE
				
				touched_unit = _find_unit_at_screen_position(event.position)
			elif active_touches.size() == 2:
				current_state = CameraState.PINCH_ZOOM
				var keys = active_touches.keys()
				pinch_initial_distance = active_touches[keys[0]].distance_to(active_touches[keys[1]])
				pinch_initial_zoom = zoom
				pinch_center = (active_touches[keys[0]] + active_touches[keys[1]]) / 2.0
				touch_moved_exceeded = true
				touched_unit = null
				drag_history.clear()
		else:
			active_touches.erase(event.index)
			if active_touches.size() == 1:
				current_state = CameraState.MANUAL_DRAG
				var keys = active_touches.keys()
				touch_start_global_pos = active_touches[keys[0]]
				drag_history.clear()
			elif active_touches.size() == 0:
				if current_state == CameraState.MANUAL_DRAG and not touch_moved_exceeded:
					if touched_unit and touched_unit.has_method("_on_tap_received"):
						touched_unit._on_tap_received()
				elif current_state == CameraState.MANUAL_DRAG and touch_moved_exceeded:
					_calculate_inertia_velocity()
					if velocity.length() > 50.0:
						current_state = CameraState.INERTIA
					else:
						current_state = CameraState.IDLE
				else:
					current_state = CameraState.IDLE
				touched_unit = null
				drag_history.clear()

	elif event is InputEventScreenDrag:
		active_touches[event.index] = event.position
		
		if active_touches.size() == 1 and current_state != CameraState.PINCH_ZOOM:
			var drag_dist = (event.position - touch_start_global_pos).length()
			if drag_dist > deadzone:
				touch_moved_exceeded = true
				current_state = CameraState.MANUAL_DRAG
				touched_unit = null
			
			if current_state == CameraState.MANUAL_DRAG:
				global_position -= (event.relative / zoom) * drag_sensitivity
				_record_drag_sample(global_position)

		elif active_touches.size() == 2:
			current_state = CameraState.PINCH_ZOOM
			var keys = active_touches.keys()
			var dist = active_touches[keys[0]].distance_to(active_touches[keys[1]])
			if pinch_initial_distance > 1.0:
				var factor = dist / pinch_initial_distance
				var new_zoom_val = clamp(pinch_initial_zoom.x * factor, min_zoom, max_zoom)
				
				zoom = Vector2(new_zoom_val, new_zoom_val)
				_clamp_camera()

	# Mouse fallback for desktop testing
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				touch_start_global_pos = event.position
				touch_moved_exceeded = false
				current_state = CameraState.MANUAL_DRAG
				velocity = Vector2.ZERO
				drag_history.clear()
				touched_unit = _find_unit_at_screen_position(event.position)
			else:
				if not touch_moved_exceeded:
					if touched_unit and touched_unit.has_method("_on_tap_received"):
						touched_unit._on_tap_received()
				
				_calculate_inertia_velocity()
				if velocity.length() > 50.0:
					current_state = CameraState.INERTIA
				else:
					current_state = CameraState.IDLE
				touched_unit = null
				drag_history.clear()
		elif event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if event.pressed:
				var zoom_factor = 1.1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.1
				var new_z = clamp(zoom.x * zoom_factor, min_zoom, max_zoom)
				zoom = Vector2(new_z, new_z)
				_clamp_camera()

	elif event is InputEventMouseMotion and current_state == CameraState.MANUAL_DRAG:
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			var drag_dist = (event.position - touch_start_global_pos).length()
			if drag_dist > deadzone:
				touch_moved_exceeded = true
				touched_unit = null
			
			global_position -= (event.relative / zoom) * drag_sensitivity
			_record_drag_sample(global_position)

func _record_drag_sample(pos: Vector2):
	var now = Time.get_ticks_msec() / 1000.0
	drag_history.append({"pos": pos, "time": now})
	while drag_history.size() > 0 and now - drag_history[0].time > 0.1:
		drag_history.pop_front()

func _calculate_inertia_velocity():
	if drag_history.size() < 2:
		velocity = Vector2.ZERO
		return
	var oldest = drag_history[0]
	var newest = drag_history[drag_history.size() - 1]
	var dt = newest.time - oldest.time
	if dt > 0.001:
		velocity = (newest.pos - oldest.pos) / dt
	else:
		velocity = Vector2.ZERO

func _find_unit_at_screen_position(screen_pos: Vector2) -> Node2D:
	var world_pos = get_canvas_transform().affine_inverse() * screen_pos
	var space_state = get_world_2d().direct_space_state
	var query = PhysicsPointQueryParameters2D.new()
	query.position = world_pos
	query.collide_with_areas = true
	query.collide_with_bodies = false
	
	var results = space_state.intersect_point(query)
	for result in results:
		var collider = result.get("collider")
		if collider and collider is Area2D:
			var parent = collider.get_parent()
			if parent and parent.name.begins_with("AT_Unit"):
				return parent
	return null

func pan_to_target(target_pos: Vector2):
	if current_tween and current_tween.is_valid():
		current_tween.kill()
	
	current_state = CameraState.AUTO_TWEEN
	current_tween = create_tween().set_parallel(false)
	current_tween.tween_property(self, "global_position", target_pos, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	current_tween.finished.connect(func():
		if current_state == CameraState.AUTO_TWEEN:
			current_state = CameraState.IDLE
	)

func _update_territory_parameters():
	var x_min = 102.0
	var x_max = 1050.0
	var y_min = 80.0
	var y_max = 568.0
	
	territory_center = Vector2((x_min + x_max) / 2.0, (y_min + y_max) / 2.0)
	half_width = (x_max - x_min) / 2.0
	half_height = (y_max - y_min) / 2.0
	
	var vp_size = get_viewport_rect().size
	if vp_size.x <= 0: vp_size = Vector2(1152, 648)
	
	min_zoom = min(vp_size.x / (half_width * 2.0), vp_size.y / (half_height * 2.0)) * min_zoom_margin
	safe_area_zoom = (vp_size.x / 2.0) / half_width + (vp_size.y / 2.0) / half_height

func update_territory_bounds(x_min: float, x_max: float, y_min: float, y_max: float):
	territory_center = Vector2((x_min + x_max) / 2.0, (y_min + y_max) / 2.0)
	half_width = (x_max - x_min) / 2.0
	half_height = (y_max - y_min) / 2.0
	
	rhombus_polygon = PackedVector2Array([
		Vector2(x_max / 2.0 + x_min / 2.0, y_min), # Top approximation or exact
		Vector2(x_max, territory_center.y),
		Vector2(x_max / 2.0 + x_min / 2.0, y_max),
		Vector2(x_min, territory_center.y)
	])
	
	var vp_size = get_viewport_rect().size
	min_zoom = min(vp_size.x / (half_width * 2.0), vp_size.y / (half_height * 2.0)) * min_zoom_margin
	safe_area_zoom = (vp_size.x / 2.0) / half_width + (vp_size.y / 2.0) / half_height
	
	_clamp_camera()

func _clamp_camera():
	if Geometry2D.is_point_in_polygon(global_position, rhombus_polygon):
		return
	
	# If outside rhombus polygon, project to the closest point on the perimeter
	var closest_point = _get_closest_point_on_polygon(global_position, rhombus_polygon)
	global_position = closest_point

func _get_closest_point_on_polygon(pt: Vector2, poly: PackedVector2Array) -> Vector2:
	var min_dist_sq = INF
	var closest = pt
	var count = poly.size()
	
	for i in range(count):
		var a = poly[i]
		var b = poly[(i + 1) % count]
		var p = Geometry2D.get_closest_point_to_segment(pt, a, b)
		var dist_sq = pt.distance_squared_to(p)
		if dist_sq < min_dist_sq:
			min_dist_sq = dist_sq
			closest = p
			
	return closest
