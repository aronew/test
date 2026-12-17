class_name Biomes
## Look and rules of each biome: palettes for the terrain, back wall and backdrop shaders, lighting, and
## the generator settings. All names and art direction are original.

const DEFS := {
	"undercroft": {
		"title": "Hollow Ramparts", "sub": "where the old watch fell silent",
		"ambient": Color(0.52, 0.55, 0.74), "light": Color(1.0, 0.66, 0.34), "hero_light": Color(0.75, 0.82, 1.0),
		"terrain": {"c_deep": Color("0b0c18"), "c_dark": Color("23263f"), "c_mid": Color("383e60"), "c_light": Color("5c6a96"),
			"c_hi": Color("a9bde8"), "c_moss": Color("1f5a4c"), "c_moss_hi": Color("58b47a"), "c_wood": Color("5a3b2a"), "c_wood_hi": Color("a8763f"),
			"moss_amount": 0.5, "course": 12.0, "block": 24.0},
		"wall": {"c_a": Color("1a1d3a"), "c_b": Color("22264a"), "c_c": Color("2e3562"), "c_line": Color("0c0d1c"), "c_stain": Color("0f2a2c"), "hole": 0.56},
		"sky": {"sky_top": Color("05060f"), "sky_mid": Color("141a3e"), "sky_low": Color("4b4f86"), "fog_col": Color("5b659c"),
			"near_col": Color("0a0c1c"), "moon_col": Color("eef3ff"), "window_col": Color("ffb85c"), "cavern": 0.0, "glow_low": 0.0, "horizon": 0.60},
		"fog": Color(0.35, 0.42, 0.7, 0.10), "dust": Color(0.8, 0.85, 1.0, 0.5), "music": "ramparts", "cloth": Color("a8324a"), "glow": Color("7ff6ff"),
	},
	"cistern": {
		"title": "Drowned Cisterns", "sub": "the water remembers every name",
		"ambient": Color(0.26, 0.42, 0.46), "light": Color(0.55, 1.0, 0.85), "hero_light": Color(0.8, 1.0, 0.95),
		"terrain": {"c_deep": Color("050d10"), "c_dark": Color("12282c"), "c_mid": Color("1d3d42"), "c_light": Color("346a69"),
			"c_hi": Color("7fd1b9"), "c_moss": Color("24663a"), "c_moss_hi": Color("8fe07a"), "c_wood": Color("3d3a35"), "c_wood_hi": Color("8a8468"),
			"moss_amount": 0.85, "course": 8.0, "block": 16.0},
		"wall": {"c_a": Color("0a1a1f"), "c_b": Color("0f252b"), "c_c": Color("17363b"), "c_line": Color("040b0d"), "c_stain": Color("1a4a34"), "hole": 0.54},
		"sky": {"sky_top": Color("020809"), "sky_mid": Color("06181c"), "sky_low": Color("0f3a3b"), "fog_col": Color("1f6a62"),
			"near_col": Color("030a0b"), "moon_col": Color("b8ffe6"), "window_col": Color("7dffd0"), "cavern": 1.0, "glow_low": 0.0, "horizon": 0.60},
		"fog": Color(0.2, 0.7, 0.6, 0.12), "dust": Color(0.6, 1.0, 0.85, 0.6), "dust_rise": -2.0, "music": "cisterns", "cloth": Color("2f7a8a"), "glow": Color("8affc0"),
	},
	"foundry": {
		"title": "Cinder Foundry", "sub": "the bellows never learned to stop",
		"ambient": Color(0.50, 0.33, 0.30), "light": Color(1.0, 0.55, 0.25), "hero_light": Color(1.0, 0.9, 0.8),
		"terrain": {"c_deep": Color("0d0707"), "c_dark": Color("2a1716"), "c_mid": Color("402322"), "c_light": Color("6e3d33"),
			"c_hi": Color("d18a55"), "c_moss": Color("5a2a16"), "c_moss_hi": Color("ff8a3a"), "c_wood": Color("2a2a30"), "c_wood_hi": Color("7a7f8c"),
			"moss_amount": 0.25, "course": 16.0, "block": 32.0},
		"wall": {"c_a": Color("1a0e0e"), "c_b": Color("241414"), "c_c": Color("351d1b"), "c_line": Color("090404"), "c_stain": Color("3a1a0c"), "hole": 0.55},
		"sky": {"sky_top": Color("0a0303"), "sky_mid": Color("2a0d0a"), "sky_low": Color("6a2413"), "fog_col": Color("8a3a1c"),
			"near_col": Color("0b0404"), "moon_col": Color("ffd0a0"), "window_col": Color("ffb040"), "cavern": 0.0, "glow_low": 0.55, "horizon": 0.56, "stars": 0.0, "moon_size": 0.0},
		"fog": Color(0.9, 0.4, 0.15, 0.10), "dust": Color(1.0, 0.6, 0.3, 0.8), "dust_rise": 16.0, "music": "foundry", "cloth": Color("c9702a"), "glow": Color("ffb04a"),
	},
	"belfry": {
		"title": "The Belfry", "sub": "it tolls for no one now",
		"ambient": Color(0.40, 0.36, 0.56), "light": Color(0.85, 0.7, 1.0), "hero_light": Color(0.9, 0.85, 1.0),
		"terrain": {"c_deep": Color("0b0812"), "c_dark": Color("221a33"), "c_mid": Color("33284d"), "c_light": Color("5a4a82"),
			"c_hi": Color("b59cf0"), "c_moss": Color("3a2a66"), "c_moss_hi": Color("9a7aff"), "c_wood": Color("3a2c2a"), "c_wood_hi": Color("9a7a5a"),
			"moss_amount": 0.2, "course": 12.0, "block": 24.0},
		"wall": {"c_a": Color("130f22"), "c_b": Color("1b1530"), "c_c": Color("2a2148"), "c_line": Color("07050d"), "c_stain": Color("1a1030"), "hole": 0.50},
		"sky": {"sky_top": Color("07040f"), "sky_mid": Color("231548"), "sky_low": Color("7a4a8a"), "fog_col": Color("8a6ab0"),
			"near_col": Color("0c0818"), "moon_col": Color("ffe8f4"), "window_col": Color("d0a0ff"), "cavern": 0.0, "glow_low": 0.0, "horizon": 0.66, "moon_size": 40.0},
		"fog": Color(0.6, 0.45, 0.9, 0.10), "dust": Color(0.9, 0.8, 1.0, 0.5), "music": "belfry", "cloth": Color("6a3a9a"), "glow": Color("d0a0ff"),
	},
}

static func def(id: String) -> Dictionary:
	return DEFS.get(id, DEFS["undercroft"])
