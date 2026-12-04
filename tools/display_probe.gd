extends SceneTree
func _initialize() -> void:
	for i in DisplayServer.get_screen_count():
		print("SCREEN ",i," pos=",DisplayServer.screen_get_position(i)," size=",DisplayServer.screen_get_size(i)," scale=",DisplayServer.screen_get_scale(i)," dpi=",DisplayServer.screen_get_dpi(i)," usable=",DisplayServer.screen_get_usable_rect(i))
	quit()
