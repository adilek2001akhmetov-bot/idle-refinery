extends Node2D

@onready var selection_area = $SelectionArea
@onready var selection_indicator = $SelectionIndicator

var is_selected := false

func _ready():
	selection_indicator.visible = false
	selection_area.input_event.connect(_on_selection_area_input_event)

func _on_selection_area_input_event(_viewport, event, _shape_idx):
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			is_selected = !is_selected
			selection_indicator.visible = is_selected
