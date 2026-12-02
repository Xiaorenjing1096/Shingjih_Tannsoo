extends Control
## Portrait of the three-eyed spring keeper, shared by the landing party encounters.

const PORTRAIT := preload("res://art/spring_keeper.png")

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(96,96)
	resized.connect(queue_redraw)

func _draw() -> void:
	var side := minf(size.x,size.y)
	if side <= 0:
		return
	var extent := Vector2.ONE*floorf(side)
	draw_texture_rect(PORTRAIT,Rect2(((size-extent)*0.5).round(),extent),false)
