class_name HudFormat
extends RefCounted
## Text formatting for the HUD. Pure static functions, covered by tests/test_ui_hud.gd.

const NO_TIME := "-:--.---"


## Race / lap time as M:SS.mmm ("1:23.457"). Negative, NaN and infinite times (no time
## yet, did not finish) give "-:--.---".
static func time_text(seconds: float) -> String:
	if is_nan(seconds) or is_inf(seconds) or seconds < 0.0:
		return NO_TIME
	var ms := int(round(seconds * 1000.0))
	@warning_ignore("integer_division")
	var minutes := ms / 60000
	@warning_ignore("integer_division")
	var secs := (ms / 1000) % 60
	return "%d:%02d.%03d" % [minutes, secs, ms % 1000]


## Gap to another time as "+S.mmm" (or "+M:SS.mmm" from a minute up).
static func gap_text(seconds: float) -> String:
	if is_nan(seconds) or is_inf(seconds):
		return ""
	var ms := int(round(absf(seconds) * 1000.0))
	var sign_text := "-" if seconds < 0.0 and ms > 0 else "+"
	if ms >= 60000:
		return sign_text + time_text(ms / 1000.0)
	@warning_ignore("integer_division")
	return "%s%d.%03d" % [sign_text, ms / 1000, ms % 1000]


## "st", "nd", "rd" or "th".
static func ordinal_suffix(n: int) -> String:
	var a := absi(n)
	var tens := a % 100
	if tens >= 11 and tens <= 13:
		return "th"
	match a % 10:
		1: return "st"
		2: return "nd"
		3: return "rd"
	return "th"


## "1st", "2nd", "3rd", "4th", "11th", "22nd" ...
static func ordinal(n: int) -> String:
	return "%d%s" % [n, ordinal_suffix(n)]


## Whole percent of a 0..1 value, rounded DOWN so that only a full meter reads 100
## (0.999 -> 99). Clamped to 0..100.
static func percent(v01: float) -> int:
	if is_nan(v01):
		return 0
	return clampi(int(floor(v01 * 100.0 + 1.0e-6)), 0, 100)


## "65%".
static func percent_text(v01: float) -> String:
	return "%d%%" % percent(v01)


## Battery pickup text: kind 0 = Cell "+15%", kind 1 = Power Cell "+30%".
static func charge_text(kind: int) -> String:
	return "+30%" if kind == 1 else "+15%"


## Speedometer reading: metres per second (signed) to whole km/h (unsigned).
static func kmh(metres_per_second: float) -> int:
	if is_nan(metres_per_second):
		return 0
	return int(round(absf(metres_per_second) * 3.6))


## "2/3"; the lap is clamped to 1..total (lap 0 = before the first line crossing).
static func lap_text(lap: int, total: int) -> String:
	var t := maxi(total, 1)
	return "%d/%d" % [clampi(lap, 1, t), t]


## Seconds left with one decimal ("1.3").
static func seconds_text(seconds: float) -> String:
	return "%.1f" % maxf(seconds, 0.0)
