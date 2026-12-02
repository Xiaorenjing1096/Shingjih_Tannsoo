extends Node

var enabled := true
var music := true
var cache: Dictionary = {}
var voices: Array[AudioStreamPlayer] = []
var score := [0,7,12,14,10,7,3,5,0,3,7,12,15,10,7,3,5,12,15,17,15,12,8,7,3,10,14,17,14,10,7,2]
var beat := 0
var clock := 0.0
var end_notes := 0
var cursor := 0

func _ready() -> void:
	for i in 10:
		var v := AudioStreamPlayer.new()
		add_child(v)
		voices.append(v)

func tone(freq: float, seconds: float, gain: float, kind: int = 0) -> void:
	if not enabled: return
	var key := "%s/%s/%s" % [roundi(freq*10),seconds,kind]
	if not cache.has(key):
		var wave := AudioStreamWAV.new()
		var rate := 16000
		wave.format = AudioStreamWAV.FORMAT_16_BITS
		wave.mix_rate = rate
		var frames := int(seconds*rate)
		var samples := PackedByteArray()
		samples.resize(frames*2)
		for i in frames:
			var t := float(i)/rate
			var phase := TAU*t*freq
			var sample := sin(phase)*0.78 + sin(phase*2)*0.16 + sin(phase*3)*0.06
			if kind == 1: sample = 2.0/PI*asin(sin(phase))
			if kind == 2: sample = sin(phase+2.2*sin(phase*1.503))
			var attack := minf(t/(0.033 if kind == 0 else 0.006),1.0)
			var env := attack * pow(maxf(0,1.0-t/seconds),1.65)
			samples.encode_s16(i*2,clampi(roundi(sample*env*27000),-32768,32767))
		wave.data = samples
		cache[key] = wave
	var player := voices[cursor%voices.size()]
	cursor += 1
	player.stream = cache[key]
	player.volume_db = gain
	player.play()

func event(id: String) -> void:
	match id:
		"tap": tone(710,0.055,-21,1)
		"enter": tone(410,0.14,-18); tone(613,0.23,-22)
		"build": tone(218,0.13,-13,2); tone(659,0.35,-18)
		"error": tone(116,0.17,-16,2)
		"stage": tone(392,0.50,-16); tone(494,0.68,-21); tone(587,0.78,-22)
		"won": end_notes = 18; clock = 0.0
		"lost": tone(98,1.2,-15,2); tone(146.8,1.0,-20)

func _process(delta: float) -> void:
	if DisplayServer.get_name()=="headless": return
	if not enabled or (not music and end_notes == 0): return
	clock -= delta
	if clock > 0: return
	if end_notes > 0:
		var arp := [0,4,7,12,16,19,24]
		tone(196.0*pow(2,arp[(18-end_notes)%7]/12.0),0.6,-16)
		end_notes -= 1
		clock = 0.22 if end_notes>0 else 3.0
		return
	var bar := beat/8
	var root_note: int = [0,-4,-2,-5][(bar/2)%4]
	if beat%4 == 0: tone(73.42*pow(2,root_note/12.0),1.8,-28)
	if beat%2 == 0 or beat%7 == 0:
		var note: int = score[(beat+bar*3)%score.size()]
		tone(220.0*pow(2,(note+root_note)/12.0),0.8,-30,1)
	clock = 0.46
	beat = (beat+1)%192

func stop_all() -> void:
	for player in voices:
		if is_instance_valid(player):
			player.stop()
			player.stream=null
	cache.clear()

func _exit_tree() -> void:
	stop_all()
