extends Button

signal pinned(feature: String, slot: int)

var feature := ""
var slot := -1
var held := 0.0
var tracking := false

func _ready() -> void:
	button_down.connect(func(): tracking=true; held=0.0)
	button_up.connect(func(): tracking=false)

func _process(delta:float) -> void:
	if not tracking or feature=="" or get_viewport().gui_is_dragging():return
	held+=delta
	if held>=0.45 and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		tracking=false
		force_drag({"terminal_feature":feature},_preview())

func _preview() -> Control:
	var image:=TextureRect.new()
	image.texture=icon
	image.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	image.custom_minimum_size=Vector2(36,36)
	image.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	return image

func _get_drag_data(_at:Vector2) -> Variant:
	if feature=="":return null
	tracking=false
	set_drag_preview(_preview())
	return {"terminal_feature":feature}

func _can_drop_data(_at:Vector2,data:Variant) -> bool:
	return slot>=0 and data is Dictionary and data.has("terminal_feature")

func _drop_data(_at:Vector2,data:Variant) -> void:
	if _can_drop_data(_at,data):pinned.emit(str(data.terminal_feature),slot)
