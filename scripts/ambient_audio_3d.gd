extends AudioStreamPlayer3D
## Configures continuous looping for 3D positional ambient audio (e.g. cabin hearth).


func _ready() -> void:
	if stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(wav.get_length() * wav.mix_rate)
	finished.connect(play)
	if not playing:
		play()
