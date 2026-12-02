extends "res://scripts/construction_card.gd"

var module_id := ""
var module_name := ""

func _get_drag_data(_at_position: Vector2) -> Variant:
	if module_id.is_empty(): return null
	var preview := TextureRect.new()
	preview.texture=symbol
	preview.custom_minimum_size=Vector2(44,44)
	preview.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	set_drag_preview(preview)
	return {"module_id": module_id}
