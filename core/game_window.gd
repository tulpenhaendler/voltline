class_name GameWindow
extends RefCounted
## The game's window on the desktop: fullscreen or not, and which screen it is on.
## main.gd and the settings menu ask this object instead of the DisplayServer, so that
## a test can give it pretend screens (a headless run has none) and see where the
## window was sent, without a real window being moved. A headless run has no window
## either: there this object just remembers what it was last asked for.

var window: Window
var headless: bool = DisplayServer.get_name() == "headless"
## Tests: the sizes of screens that are not there. While this is not empty the real
## screens are neither asked nor used, and move_to_screen() only notes where it went.
var pretend_screens: Array[Vector2i] = []

var _pretend_current: int = 0
var _asked_fullscreen: bool = false           # headless: the last set_fullscreen()


func _init(p_window: Window) -> void:
	window = p_window


func is_fullscreen() -> bool:
	if headless:
		return _asked_fullscreen
	return window.mode == Window.MODE_FULLSCREEN or window.mode == Window.MODE_EXCLUSIVE_FULLSCREEN


## Nothing is touched when the window already is what is asked for.
func set_fullscreen(on: bool) -> void:
	if headless:
		_asked_fullscreen = on
	elif on != is_fullscreen():
		window.mode = Window.MODE_FULLSCREEN if on else Window.MODE_WINDOWED


## Always at least 1 (a headless run reports none).
func screen_count() -> int:
	if not pretend_screens.is_empty():
		return pretend_screens.size()
	return maxi(DisplayServer.get_screen_count(), 1)


## The screen the window is on, 0 = the first.
func current_screen() -> int:
	if not pretend_screens.is_empty():
		return clampi(_pretend_current, 0, pretend_screens.size() - 1)
	return clampi(window.current_screen, 0, screen_count() - 1)


## Pixel size of a screen (the window's own size where the system reports none).
func screen_size(index: int) -> Vector2i:
	if not pretend_screens.is_empty():
		return pretend_screens[clampi(index, 0, pretend_screens.size() - 1)]
	var size := DisplayServer.screen_get_size(index)
	return size if size.x > 0 and size.y > 0 else window.size


## Puts the window on that screen. A fullscreen window stays fullscreen and takes the
## new screen's size (the engine does that on every desktop system); a window keeps its
## size. False when there is no such screen.
func move_to_screen(index: int) -> bool:
	if index < 0 or index >= screen_count():
		return false
	if not pretend_screens.is_empty():
		_pretend_current = index
	elif index != window.current_screen:
		window.current_screen = index
	return true
