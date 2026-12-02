extends "res://scripts/nav_chart.gd"
## Coordinates in simulation space are square cells; only this view converts them to pixels.

const GRID := Vector2i(32, 20)
const INK := Color("#0c1821")
const GRID_LINE := Color("#25343e")
const SURVEYED := Color("#153334")
const MINT := Color("#94e0cd")
const GOLD := Color("#f3c779")
const CORAL := Color("#ed987e")
var ship: Dictionary = {}
var labels: Dictionary = {}
var hover_cell := Vector2i(-1, -1)
var redraw_delay := 0.0

func _ready() -> void:
	super._ready()
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	mouse_exited.connect(func(): hover_cell = Vector2i(-1,-1); queue_redraw())

func _process(delta: float) -> void:
	age += delta
	redraw_delay -= delta
	if redraw_delay <= 0.0:
		redraw_delay = 1.0 / 15.0
		queue_redraw()

func map_rect() -> Rect2:
	var area := Rect2(12, 44, maxf(32, size.x - 24), maxf(20, size.y - 90))
	var unit := minf(area.size.x / GRID.x, area.size.y / GRID.y)
	var extent := Vector2(GRID) * unit
	return Rect2((area.get_center() - extent * 0.5).round(), extent)

func world_to_screen(point: Vector2) -> Vector2:
	var rect := map_rect()
	return rect.position + (point + Vector2(0.5,0.5)) * (rect.size.x / GRID.x)

func cell_at(point: Vector2) -> Vector2i:
	var rect := map_rect()
	if not rect.has_point(point): return Vector2i(-1,-1)
	return Vector2i(((point - rect.position) / (rect.size.x / GRID.x)).floor()).clamp(Vector2i.ZERO,GRID - Vector2i.ONE)

func plot(id: String) -> Vector2:
	if id == "" or id == "space": return world_to_screen(route.nav_position())
	return world_to_screen(route.nav_position_of(id))

func node_label_rect(id: String) -> Rect2:
	return labels.get(id, Rect2())

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var next := cell_at(event.position)
		if next != hover_cell: hover_cell = next; queue_redraw()
		return
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT or not event.pressed: return
	var cell := cell_at(event.position)
	if cell.x < 0: return
	var hit := ""
	var distance := clampf(map_rect().size.x / GRID.x * 0.56, 8, 14)
	for id in route.nav_targets():
		var gap: float = event.position.distance_to(plot(id))
		if gap < distance: hit = id; distance = gap
	if hit == "":
		for id in labels:
			if labels[id].has_point(event.position): hit = id; break
	if hit == "": hit = "@%d,%d" % [cell.x,cell.y]
	selected = hit
	picked.emit(hit)
	accept_event()

func _draw() -> void:
	if route == null or not route.free_enabled(): return
	var rect := map_rect()
	var unit := rect.size.x / GRID.x
	draw_rect(Rect2(Vector2.ZERO,size), INK)
	draw_rect(rect, Color("#101d28"))
	var count := 0
	for y in GRID.y:
		for x in GRID.x:
			if route.nav_known(Vector2i(x,y)):
				draw_rect(Rect2(rect.position + Vector2(x,y) * unit,Vector2.ONE * unit),SURVEYED)
				count += 1
	for star in dust:
		var at := rect.position + Vector2(star.x,star.y) * rect.size
		draw_rect(Rect2(at, Vector2.ONE * (1.7 if star.z > 0.8 else 1)),Color(0.75,0.86,0.9,star.z * 0.47))
	for x in range(GRID.x + 1):
		var at := rect.position + Vector2(x * unit,0)
		draw_line(at, at + Vector2(0,rect.size.y), GRID_LINE)
	for y in range(GRID.y + 1):
		var at := rect.position + Vector2(0,y * unit)
		draw_line(at, at + Vector2(rect.size.x,0), GRID_LINE)
	if hover_cell.x >= 0:
		draw_rect(Rect2(rect.position + Vector2(hover_cell)*unit, Vector2.ONE*unit), Color("#759a974e"),false,1.0)
	_draw_contacts(unit)
	var here := world_to_screen(route.nav_position())
	var nav: Dictionary = route.data.nav
	var current_endpoint := here
	if nav.mode != "idle" and nav.target != "":
		var start := world_to_screen(Vector2(nav.leg_from[0],nav.leg_from[1]))
		current_endpoint = world_to_screen(Vector2(nav.endpoint[0],nav.endpoint[1]))
		if start.distance_to(here) > 1: draw_line(start,here,Color("#4b8b82"),1.3,true)
		if here.distance_to(current_endpoint) > 1: draw_dashed_line(here, current_endpoint, MINT, 1.6, 7.0, true,true)
	if selected != "" and selected != "space" and selected != nav.target and selected != nav.anchor:
		draw_dashed_line(here, plot(selected), GOLD, 1.6, 5.0, true,true)
	_draw_bodies(unit, rect)
	var target_point := plot(selected)
	if selected != "" and selected != "space":
		var radius := clampf(unit * 0.68, 9, 20)
		for dir in [Vector2(-1,-1),Vector2(1,-1),Vector2(-1,1),Vector2(1,1)]:
			var at: Vector2 = target_point + dir * radius
			draw_line(at, at - Vector2(dir.x*4,0),GOLD,1.5)
			draw_line(at, at - Vector2(0,dir.y*4),GOLD,1.5)
	var facing := Vector2(0.8,-0.6)
	if nav.mode != "idle" and nav.target != "":
		var to := here.direction_to(current_endpoint)
		if to.length_squared() > 0.0: facing = to
	draw_circle(here,7.5,INK)
	draw_colored_polygon(PackedVector2Array([here+facing*9,here-facing*5+facing.orthogonal()*5,here-facing*2,here-facing*5-facing.orthogonal()*5]),MINT)
	draw_arc(here,11,0,TAU,24,Color("#8ed1be9e"),1.0,true)
	var font := get_theme_default_font()
	draw_string(font, Vector2(12,22),route.sector_name(),HORIZONTAL_ALIGNMENT_LEFT,-1,17,PALE)
	var coordinate: Vector2 = route.nav_position()
	var status := "船位 %.1f, %.1f   ·   探明 %d / %d 格" % [coordinate.x,coordinate.y,count,GRID.x*GRID.y]
	draw_string(font, Vector2(13, size.y-33),status,HORIZONTAL_ALIGNMENT_LEFT,-1,12,MINT)
	if size.x >= 440:
		var key := "点星体或方格选航向"
		draw_string(font,Vector2(size.x - font.get_string_size(key,HORIZONTAL_ALIGNMENT_LEFT,-1,12).x - 12,22),key,HORIZONTAL_ALIGNMENT_LEFT,-1,12,Color("#9fb7ba"))

func _draw_contacts(unit: float) -> void:
	for record in route.flight_contacts(ship):
		var point := world_to_screen(record.position)
		var risk: bool = record.kind == "storm"
		var tint := (CORAL if risk else GOLD) if record.state == "seen" else Color("#799393")
		if risk and record.state == "seen":
			var radius: float = record.risk_radius * unit
			draw_circle(point,radius,Color(tint,0.10))
			draw_arc(point,radius,0,TAU,48,Color(tint,0.75),1.2,true)
		draw_colored_polygon(PackedVector2Array([point+Vector2(0,-6),point+Vector2(6,0),point+Vector2(0,6),point+Vector2(-6,0)]),tint)
		draw_circle(point,2.0,INK)

func _draw_bodies(unit: float, rect: Rect2) -> void:
	var ports: Dictionary = route.ports()
	var font := get_theme_default_font()
	var fs := 12 if size.x < 650 else 13
	var ids: Array = route.nav_targets().duplicate()
	if selected in ids:
		ids.erase(selected)
		ids.push_front(selected)
	var names: Dictionary = {}
	var points: Dictionary = {}
	for id in ids:
		var point := plot(id)
		points[id] = point
		var tint := Color.from_string(ports[id].color,PALE)
		draw_set_transform(point,0,Vector2.ONE*clampf(unit*0.043,0.52,0.9))
		star_marker(Vector2.ZERO,id,tint)
		draw_set_transform(Vector2.ZERO)
	for id in ids:
		var point: Vector2 = points[id]
		var name_text: String = ports[id].name
		var extent := font.get_string_size(name_text,HORIZONTAL_ALIGNMENT_LEFT,-1,fs) + Vector2(6,3)
		var best := Rect2()
		var penalty := INF
		for offset in [Vector2(-extent.x*0.5,10),Vector2(-extent.x*0.5,-extent.y-10),Vector2(12,-extent.y*0.5),Vector2(-extent.x-12,-extent.y*0.5)]:
			var pos := (point + Vector2(offset)).clamp(rect.position,rect.end - extent)
			var box := Rect2(pos.round(),extent)
			var overlap := 0.0
			for other: Rect2 in names.values(): overlap += box.intersection(other.grow(1)).get_area()
			for other: Vector2 in points.values(): overlap += box.intersection(Rect2(other-Vector2(6,6),Vector2(12,12))).get_area()
			if overlap < penalty: best = box; penalty = overlap
			if penalty <= 0.0: break
		names[id] = best
		draw_rect(best,Color("#0c191fe6"))
		draw_string(font,best.position+Vector2(3,fs+1),name_text,HORIZONTAL_ALIGNMENT_LEFT,-1,fs,GOLD if id==selected else PALE)
	labels = names
