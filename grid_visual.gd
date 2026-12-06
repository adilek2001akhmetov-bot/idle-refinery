extends Node2D

const GRID_SIZE := 10
const CELL_WIDTH := 94.8
const CELL_HEIGHT := 48.8

func _draw():
	var half_width = CELL_WIDTH / 2.0
	var half_height = CELL_HEIGHT / 2.0
	var grid_color = Color(0.20, 0.23, 0.19, 0.25)

	for i in range(GRID_SIZE + 1):
		var start_a = Vector2(
			i * half_width,
			(i - GRID_SIZE) * half_height
		)
		var end_a = Vector2(
			(i - GRID_SIZE) * half_width,
			i * half_height
		)

		draw_line(start_a, end_a, grid_color, 1.0)

		var start_b = Vector2(
			-i * half_width,
			(i - GRID_SIZE) * half_height
		)
		var end_b = Vector2(
			(GRID_SIZE - i) * half_width,
			i * half_height
		)

		draw_line(start_b, end_b, grid_color, 1.0)
		
