extends Control

var kind := "star"
var ink := Color("#8fe1cf")
var portrait := -1

func _draw() -> void:
	var step_size := minf(size.x,size.y)/20.0
	var offset := ((size-Vector2(20,20)*step_size)*0.5).floor()
	draw_set_transform(offset,0.0,Vector2(step_size,step_size))
	if portrait >= 0:
		face()
		return
	var paths := {
		"star":[[10,0,12,7,19,9,13,12,10,20,8,13,1,11,7,8]],
		"oxygen":[[10,1,16,8,17,13,14,17,10,19,6,17,3,13,4,8],[6,12,8,15,11,15]],
		"power":[[11,1,4,11,9,11,8,19,17,7,11,7]],
		"food":[[3,10,17,10,15,15,12,17,7,17,4,14],[6,7,6,4],[10,7,10,2],[14,7,14,4]],
		"parts":[[5,2,9,5,8,8,6,9,3,7,2,10,5,13,9,12,15,18,18,15,12,9,13,5,10,2]],
		"fuel":[[6,3,13,3,15,5,15,17,5,17,5,6],[8,3,8,1,13,1,13,3],[8,9,12,9,12,13,8,13]],
		"settings":[[3,5,17,5],[3,10,17,10],[3,15,17,15],[7,2,7,8],[13,7,13,13],[8,12,8,18]],
		"map":[[2,4,6,4,6,8,2,8],[8,4,12,4,12,8,8,8],[14,4,18,4,18,8,14,8],[2,11,18,11],[3,14,7,14,7,18,3,18],[10,14,15,14,15,18,10,18]],
		"signal":[[3,16,3,13],[7,16,7,10],[11,16,11,7],[15,16,15,3]],
		"target":[[2,8,2,3,7,3],[13,3,18,3,18,8],[18,13,18,18,13,18],[7,18,2,18,2,13],[7,10,13,10],[10,7,10,13]],
		"clock":[[7,2,13,2,17,6,18,11,15,16,11,18,6,17,2,12,2,7,7,2],[10,5,10,10,13,12]]
	}
	for raw in paths.get(kind,[]):
		var arr := PackedVector2Array()
		for i in range(0,raw.size(),2): arr.append(Vector2(raw[i],raw[i+1]))
		if kind=="star": draw_colored_polygon(arr,ink)
		else: draw_polyline(arr,ink,1.5,false)

func face() -> void:
	var uniforms := [Color("#d18a46"),Color("#619b95"),Color("#728cb9")]
	var hair := [Color("#423b46"),Color("#b5bec0"),Color("#442b3b")]
	var skin := [Color("#bf896b"),Color("#c59574"),Color("#986757")]
	var index := clampi(portrait,0,2)
	var pattern := [
		".......hhhh.........",".....hhhhhhhh.......","....hhhhhhhhhh......","....hsssssssshh.....",
		"....hssssslsssh.....","...hhskksskkssh.....","....sskslsksls......",".....sssssssss......",
		".....ssdssdss.......","......ssssss........",".......dssd.........","....uuwhsshwuu......",
		"..uuuuwuwwuwuuuu....",".uuuulwuuuuuuluuu...",".uuuuwuuuuuuuwuuu...","uuuuwuuuuuuwuwuuuu..",
		"uuuuwuuuukkkkwuuuu..","uuuuwuuuukkkkwuuuu..","uuuwuuuuuuuuuwuuuuu.","uuuwuuuuuuuuuwuuuuu."
	]
	var palette := {"h":hair[index],"s":skin[index],"l":skin[index].lightened(0.25),"d":skin[index].darkened(0.32),"k":Color("#30353d"),"u":uniforms[index],"w":uniforms[index].darkened(0.40)}
	for y in pattern.size():
		for x in pattern[y].length():
			var s: String = pattern[y][x]
			if palette.has(s): draw_rect(Rect2(x,y,1,1),palette[s])
	if index == 0:
		draw_rect(Rect2(4,3,11,2),Color("#707779")); draw_rect(Rect2(5,3,3,1),Color("#9be0d5")); draw_rect(Rect2(10,3,3,1),Color("#9be0d5"))
	elif index == 1:
		draw_rect(Rect2(6,8,6,1),hair[index]); draw_rect(Rect2(7,10,4,1),hair[index])
	else:
		draw_rect(Rect2(2,4,3,6),hair[index]); draw_rect(Rect2(13,4,2,4),hair[index])
