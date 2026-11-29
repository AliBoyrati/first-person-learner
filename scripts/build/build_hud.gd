class_name BuildHud
extends CanvasLayer
## Shows what the BuildTool is holding: piece, orientation, stock and keys.
## It only reads from the tool; it updates when the tool's `changed` fires.

@export var build_tool: BuildTool

@onready var _piece_label: Label = %PieceLabel
@onready var _orientation_label: Label = %OrientationLabel
@onready var _depth_label: Label = %DepthLabel
@onready var _stock_label: Label = %StockLabel
@onready var _status_label: Label = %StatusLabel
@onready var _help_label: Label = %HelpLabel
@onready var _panel: Control = $Panel

## Short names for the compact stock line.
const SHORT_NAMES: Dictionary = {
	"beam_2m": "2m beam", "beam_3m": "3m beam", "beam_4m": "4m beam",
	"beam_6m": "6m beam", "plank": "plank", "post": "post",
}


func _ready() -> void:
	if build_tool == null:
		push_error("BuildHud: 'build_tool' is not set.")
		return
	build_tool.changed.connect(_refresh)
	_refresh()


## H shows or hides the key list.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_help"):
		_help_label.visible = not _help_label.visible


func _refresh() -> void:
	# While a test runs (or shows its result) the build panel is out of the way.
	_panel.visible = build_tool.build_enabled
	var id: String = build_tool.get_selected_id()
	var kind: PieceCatalog.Kind = PieceCatalog.get_kind(id)
	_piece_label.text = "%s   (x%d left)" % [
			PieceCatalog.get_display_name(id), build_tool.inventory[id]]

	match kind:
		PieceCatalog.Kind.BEAM:
			if build_tool.get_orientation() == BuildPiece.TALL:
				_orientation_label.text = "TALL: tall side up = stronger  [F to flip]"
			else:
				_orientation_label.text = "FLAT: short side up = weaker  [F to flip]"
		PieceCatalog.Kind.PLANK:
			_orientation_label.text = "Planks lie flat. [R] turn"
		PieceCatalog.Kind.POST:
			_orientation_label.text = "Posts stand upright"
	_depth_label.visible = kind == PieceCatalog.Kind.POST
	var offset: float = build_tool.post_top_offset
	var level_note: String = " (level with bank)" if is_zero_approx(offset) else ""
	_depth_label.text = "Post top: %s m%s   Buried: %.1f m   (mouse wheel)" % [
			("%.1f" % offset) if is_zero_approx(offset) else ("%+.1f" % offset), level_note, build_tool.last_post_embed]

	var parts: PackedStringArray = []
	for i: int in PieceCatalog.ORDER.size():
		var other: String = PieceCatalog.ORDER[i]
		parts.append("%d %s x%d" % [i + 1, SHORT_NAMES[other], build_tool.inventory[other]])
	_stock_label.text = "  ".join(parts)
	_status_label.text = build_tool.status_text
