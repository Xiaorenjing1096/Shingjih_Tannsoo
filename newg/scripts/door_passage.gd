extends RefCounted

## Axis normal to the doorframe, shared by drawing, movement and layout checks.
static func axes(cells:Dictionary,doors:Dictionary) -> Dictionary:
	var result:={}
	for key:String in doors:
		var parts:=key.split(",")
		var x:=int(parts[0]);var y:=int(parts[1])
		var left:String=cells.get("%d,%d"%[x-1,y],"")
		var right:String=cells.get("%d,%d"%[x+1,y],"")
		var top:String=cells.get("%d,%d"%[x,y-1],"")
		var bottom:String=cells.get("%d,%d"%[x,y+1],"")
		var horizontal:=int(left in ["floor","door"])+int(right in ["floor","door"])
		var vertical:=int(top in ["floor","door"])+int(bottom in ["floor","door"])
		if horizontal!=vertical:
			result[key]=Vector2i.RIGHT if horizontal>vertical else Vector2i.DOWN
		else:
			result[key]=Vector2i.DOWN if left in ["wall","door"] or right in ["wall","door"] else Vector2i.RIGHT
	return result

static func allowed(door_axes:Dictionary,from:String,to:String,direction:Vector2i) -> bool:
	var axis:=direction.abs()
	return door_axes.get(from,axis)==axis and door_axes.get(to,axis)==axis
