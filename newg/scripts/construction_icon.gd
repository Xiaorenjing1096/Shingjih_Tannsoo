extends RefCounted

const Deck = preload("res://scripts/voyage_board.gd")
const SYMBOLS := preload("res://art/workshop_icons.png")
const SYMBOL_IDS := ["hull","trim","wall","door","erase","inspect","blueprint","undo","leave_yard","yard","crew","map","workshop","ore","ice","silica","fiber","parts","fuel","food","power","swatch","remove_decor"]
static var _icons:Dictionary={}
static var _fittings:Image

static func sample(id:String,paint:String="mint") -> Texture2D:
	var dyed:=id in Deck.FITTING_IDS or id=="swatch"
	var key:=id+"/"+paint if dyed else id
	if _icons.has(key):return _icons[key]
	var texture:Texture2D
	if id in Deck.MACHINE_IDS:
		var i:=Deck.MACHINE_IDS.find(id)
		var at:=Vector2i(i%6*36,floori(i/6.0)*52)
		texture=_region(Deck.MACHINE_ATLAS,Rect2i(at,Deck.MACHINE_SIZES[i]*16))
	elif id in Deck.FITTING_IDS:
		var i:=Deck.FITTING_IDS.find(id)
		var dim:Vector2i=Deck.FITTING_SIZES[i]
		if _fittings==null:_fittings=Deck.FITTINGS.get_image()
		var base:=_fittings.get_region(Rect2i(Vector2i(i*96,0),dim))
		var mask:=_fittings.get_region(Rect2i(Vector2i(i*96,64),dim))
		_tint(mask,Deck.PAINT.get(paint,Color.WHITE))
		base.blend_rect(mask,Rect2i(Vector2i.ZERO,dim),Vector2i.ZERO)
		texture=ImageTexture.create_from_image(base)
	elif id in SYMBOL_IDS:
		var i:=SYMBOL_IDS.find(id)
		var region:=Rect2i(i%8*24,floori(i/8.0)*24,24,24)
		if id=="swatch":
			var img:=SYMBOLS.get_image().get_region(region)
			_tint(img,Deck.PAINT.get(paint,Color.WHITE))
			texture=ImageTexture.create_from_image(img)
		else:texture=_region(SYMBOLS,region)
	else:return null
	_icons[key]=texture
	return texture

static func _region(sheet:Texture2D,area:Rect2i) -> AtlasTexture:
	var texture:=AtlasTexture.new()
	texture.atlas=sheet
	texture.region=Rect2(area)
	texture.filter_clip=true
	return texture

static func _tint(img:Image,color:Color) -> void:
	for y in img.get_height():
		for x in img.get_width():
			img.set_pixel(x,y,img.get_pixel(x,y)*color)
