extends RefCounted

## One 24-hour game day takes 20 real minutes at 1x.
const REAL_SECONDS_PER_DAY := 1200.0
const GAME_SECONDS_PER_DAY := 86400.0
const GAME_SECONDS_PER_REAL_SECOND := GAME_SECONDS_PER_DAY / REAL_SECONDS_PER_DAY
const DAYS_PER_MONTH := 30
const MONTHS_PER_YEAR := 12
const DAYS_PER_YEAR := DAYS_PER_MONTH * MONTHS_PER_YEAR
const START_SECONDS := 6.0 * 3600.0
const START_YEAR := 3000

static func advance(current_seconds: float, real_seconds: float, speed: float) -> float:
	return maxf(0.0, current_seconds) + maxf(0.0, real_seconds) * clampf(speed, 1.0, 3.0) * GAME_SECONDS_PER_REAL_SECOND

static func parts(calendar_seconds: float) -> Dictionary:
	var total := maxi(0, floori(maxf(0.0, calendar_seconds)))
	var day_index := floori(float(total) / GAME_SECONDS_PER_DAY)
	var second_of_day := total % floori(GAME_SECONDS_PER_DAY)
	var year_index := floori(float(day_index) / DAYS_PER_YEAR)
	var day_of_year := day_index % DAYS_PER_YEAR
	return {
		"year": START_YEAR + year_index,
		"month": floori(float(day_of_year) / DAYS_PER_MONTH) + 1,
		"day": day_of_year % DAYS_PER_MONTH + 1,
		"hour": floori(float(second_of_day) / 3600.0),
		"minute": floori(float(second_of_day % 3600) / 60.0)
	}

static func compact(calendar_seconds: float) -> String:
	var value: Dictionary = parts(calendar_seconds)
	return "世代%d年  %02d月%02d日  %02d:%02d" % [
		int(value.year), int(value.month), int(value.day), int(value.hour), int(value.minute)
	]

static func long(calendar_seconds: float) -> String:
	var value: Dictionary = parts(calendar_seconds)
	return "世代 %d 年  ·  %d 月 %d 日  ·  %02d:%02d" % [
		int(value.year), int(value.month), int(value.day), int(value.hour), int(value.minute)
	]
