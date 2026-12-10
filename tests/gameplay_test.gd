extends SceneTree


func finish_suite(exit_code: int) -> void:
	# --fixed-fps 可能先于音频线程跑完整个场景。退出前留出几个混音周期，让混音器释放已停播的音频。
	paused = true
	for voice: AudioStreamPlayer2D in root.find_children("*", "AudioStreamPlayer2D", true, false):
		if voice.bus == &"SFX":
			voice.stop()
	var mix_period := AudioServer.get_time_since_last_mix() + AudioServer.get_time_to_next_mix()
	var deadline := Time.get_ticks_usec() + ceili(1_000_000 * maxf(0.1, 4.0 * mix_period))
	while Time.get_ticks_usec() < deadline:
		await process_frame
	quit(exit_code)
