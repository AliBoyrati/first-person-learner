class_name ResultPanel
extends CanvasLayer
## Big readable "bridge held / bridge failed" panel shown at the end of a test.

## The player pressed the reset button.
signal reset_requested

@onready var _title: Label = %TitleLabel
@onready var _message: Label = %MessageLabel
@onready var _panel: Control = $Panel


func _ready() -> void:
	hide_result()
	(%ResetButton as Button).pressed.connect(func() -> void: reset_requested.emit())


func show_result(success: bool, message: String) -> void:
	_title.text = "SUCCESS" if success else "FAILED"
	_title.add_theme_color_override("font_color",
			Color(0.4, 1.0, 0.45) if success else Color(1.0, 0.45, 0.4))
	_message.text = message
	_panel.visible = true


func hide_result() -> void:
	_panel.visible = false
