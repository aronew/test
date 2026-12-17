extends RefCounted
## Every sound the code asks for must exist and load; music must be set to loop.

func run(h) -> void:
	var names := {}
	var re := RegEx.new()
	re.compile("Sfx\\.play\\(\"([a-z0-9_%]+)\"(?: if [^\"]+ else \"([a-z0-9_]+)\")?")
	var re2 := RegEx.new()
	re2.compile("\"([a-z0-9_]+)\" if .+? else \"([a-z0-9_]+)\"")
	var stack := ["res://src"]
	while not stack.is_empty():
		var d: String = stack.pop_back()
		for sub in DirAccess.get_directories_at(d):
			stack.append(d + "/" + sub)
		for f in DirAccess.get_files_at(d):
			if not f.ends_with(".gd"):
				continue
			var src := FileAccess.get_file_as_string(d + "/" + f)
			for line in src.split("\n"):
				if not line.contains("Sfx.play("):
					continue
				for m in re.search_all(line):
					names[m.get_string(1)] = true
					if m.get_string(2) != "":
						names[m.get_string(2)] = true
				for m in re2.search_all(line):
					names[m.get_string(1)] = true
					names[m.get_string(2)] = true
	names.erase("step%d")
	for i in 3:
		names["step%d" % (i + 1)] = true
	var missing: Array = []
	for n: String in names:
		if Sfx._stream(n, "sfx") == null:
			missing.append(n)
	print("    sounds asked for by the code: %d, missing: %s" % [names.size(), str(missing)])
	h.expect("every sound effect loads", missing.is_empty())
	var bad: Array = []
	for n: String in ["title", "ramparts", "cisterns", "foundry", "belfry", "rest"]:
		var st := Sfx._stream(n, "music")
		if st == null or not (st is AudioStreamOggVorbis) or st.get_length() < 30.0:
			bad.append(n)
			continue
		Sfx.music(n, 0.05)
		if not (st as AudioStreamOggVorbis).loop:
			bad.append(n + " (no loop)")
	h.expect("every music track loads and loops", bad.is_empty())
	if not bad.is_empty():
		print("    bad music: ", bad)
	var unused: Array = []
	for f in DirAccess.get_files_at("res://assets/audio/sfx"):
		if f.ends_with(".wav") and not names.has(f.get_basename()):
			unused.append(f.get_basename())
	print("    sound files nothing plays: ", unused)
