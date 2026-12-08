extends Node2D

@onready var selection_area = $SelectionArea
@onready var selection_indicator = $SelectionIndicator

var is_selected := false

func _ready():
	selection_indicator.visible = false

func _on_tap_received():
	is_selected = !is_selected
	selection_indicator.visible = is_selected
