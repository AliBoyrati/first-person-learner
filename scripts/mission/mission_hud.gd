class_name MissionHud
extends CanvasLayer
## Heads-up display for the bridge test: stress bar, cart distance, key help.

@export var bridge_test: BridgeTest

@onready var _test_box: Control = %TestBox
@onready var _bar: ProgressBar = %StressBar
@onready var _stress_label: Label = %StressLabel
@onready var _cart_label: Label = %CartLabel
@onready var _bend_label: Label = %BendLabel
@onready var _help_label: Label = %HelpLabel

var _last_state: int = -1


func _ready() -> void:
	_bend_label.text = "Bending shown %d times larger than real" % roundi(BridgeTest.EXAGGERATION)


func _process(_delta: float) -> void:
	if bridge_test == null:
		return
	var state: BridgeTest.State = bridge_test.state
	if state != _last_state:
		_last_state = state
		_test_box.visible = state != BridgeTest.State.BUILDING
		match state:
			BridgeTest.State.BUILDING:
				_help_label.text = "Enter or red button + E: start test    V: stress colours\n" \
						+ "F9: demo bridge that holds    F10: demo bridge that breaks"
			BridgeTest.State.RUNNING:
				_help_label.text = "Backspace: stop test    V: stress colours"
			_:
				_help_label.text = "R: reset and rebuild    V: stress colours"
	if state == BridgeTest.State.BUILDING:
		return
	_bar.value = clampf(bridge_test.current_utilization, 0.0, 1.2) * 100.0
	_stress_label.text = "Stress now %d%%   peak %d%%   (100%% = it breaks)" % [
			roundi(bridge_test.current_utilization * 100.0),
			roundi(bridge_test.peak_utilization * 100.0)]
	if bridge_test.cart != null and is_instance_valid(bridge_test.cart):
		var to_go: float = BridgeTest.TARGET_X - bridge_test.cart.global_position.x
		_cart_label.text = "Cart: %.1f m to the far bank   time %d s" % [
				maxf(to_go, 0.0), roundi(bridge_test.elapsed)]
