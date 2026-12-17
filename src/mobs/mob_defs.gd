class_name MobDefs
## Enemy definitions. Original creatures; timings follow the kit's archetype medians
## (wind-up, cooldown, lock-after, reach, turn delay). Every attack is telegraphed 0.32 s before release.

const TELEGRAPH := 0.32
const GLOBAL_CD := 1.0

const DEFS := {
	"husk": {"name": "Hollow Thrall", "ai": "melee", "life": 150, "speed": 1.0, "turn": 0.3, "hw": 0.38, "hh": 1.7, "keep": 1.3,
		"gold": 1.0, "rig": "husk", "can_elite": true,
		"skills": [{"id": "slash", "type": "melee", "charge": 0.6, "cd": 1.05, "lock": 0.3, "reach": 2.1, "up": 0.3, "down": 0.2, "power": 10, "kb": 0.22}]},
	"stalker": {"name": "Rotfang", "ai": "melee", "life": 120, "speed": 1.35, "turn": 0.28, "hw": 0.4, "hh": 1.3, "keep": 1.2,
		"gold": 1.0, "rig": "stalker", "can_elite": true,
		"skills": [
			{"id": "pounce", "type": "leap", "charge": 0.5, "cd": 4.0, "lock": 0.35, "reach": 6.5, "min": 2.8, "up": 0.5, "down": 0.3, "power": 12, "kb": 0.3, "dist": 5.5, "height": 1.3},
			{"id": "bite", "type": "melee", "charge": 0.45, "cd": 0.9, "lock": 0.25, "reach": 1.7, "up": 0.2, "down": 0.2, "power": 9, "kb": 0.18}]},
	"archer": {"name": "Ashen Bowman", "ai": "ranged", "life": 120, "speed": 1.0, "turn": 0.35, "hw": 0.35, "hh": 1.7, "keep": 7.0, "flee": 3.0,
		"gold": 1.0, "rig": "archer", "can_elite": true, "detect_up": 5.0, "detect_down": 4.0,
		"skills": [
			{"id": "shove", "type": "melee", "charge": 0.4, "cd": 1.6, "lock": 0.3, "reach": 1.5, "up": 0.2, "down": 0.2, "power": 7, "kb": 0.4},
			{"id": "shoot", "type": "shoot", "charge": 0.7, "cd": 1.0, "lock": 0.1, "reach": 13.0, "up": 2.0, "down": 2.0, "power": 12, "kb": 0.12, "speed": 0.36, "aimed": true}]},
	"ram": {"name": "Gorebell", "ai": "charger", "life": 140, "speed": 0.9, "turn": 0.75, "hw": 0.55, "hh": 1.4, "keep": 1.0,
		"gold": 1.2, "rig": "ram", "can_elite": true, "kb_res": 0.4,
		"skills": [{"id": "rush", "type": "rush", "charge": 0.5, "cd": 1.6, "lock": 0.75, "reach": 8.0, "min": 1.5, "up": 0.2, "down": 0.2, "power": 15, "kb": 0.5, "speed": 0.2, "dist": 9.0}]},
	"wisp": {"name": "Gloom Moth", "ai": "flyer", "life": 40, "speed": 1.1, "turn": 0.1, "hw": 0.35, "hh": 0.7, "keep": 3.0,
		"gold": 0.6, "rig": "moth", "can_elite": false, "fly": true,
		"skills": [{"id": "dive", "type": "dash", "charge": 0.5, "cd": 1.4, "lock": 0.4, "reach": 4.2, "up": 3.2, "down": 3.2, "power": 10, "kb": 0.2, "speed": 0.26, "dist": 5.0}]},
	"sapper": {"name": "Cinder Sapper", "ai": "bomber", "life": 110, "speed": 1.4, "turn": 0.5, "hw": 0.4, "hh": 1.5, "keep": 6.0, "flee": 3.5,
		"gold": 1.2, "rig": "sapper", "can_elite": true, "detect_up": 4.0, "detect_down": 4.0,
		"skills": [{"id": "lob", "type": "lob", "charge": 0.5, "cd": 1.9, "lock": 0.3, "reach": 9.0, "up": 4.0, "down": 4.0, "power": 15, "kb": 0.35, "radius": 2.0, "fuse": 1.1}]},
	"bulwark": {"name": "Gate Warden", "ai": "melee", "life": 200, "speed": 0.8, "turn": 0.45, "hw": 0.45, "hh": 1.8, "keep": 1.4,
		"gold": 1.5, "rig": "bulwark", "can_elite": true, "shield": true, "kb_res": 0.5,
		"skills": [{"id": "bash", "type": "melee", "charge": 0.55, "cd": 1.65, "lock": 0.45, "reach": 2.3, "up": 0.3, "down": 0.2, "power": 10, "kb": 0.45, "lunge": 0.22}]},
	"shade": {"name": "Veiled One", "ai": "blinker", "life": 215, "speed": 1.2, "turn": 0.3, "hw": 0.35, "hh": 1.7, "keep": 1.3,
		"gold": 1.6, "rig": "shade", "can_elite": true,
		"skills": [
			{"id": "blink", "type": "blink", "charge": 0.5, "cd": 3.0, "lock": 0.05, "reach": 11.0, "min": 3.0, "up": 4.0, "down": 4.0, "power": 0, "kb": 0.0},
			{"id": "stab", "type": "melee", "charge": 0.5, "cd": 1.0, "lock": 0.25, "reach": 2.0, "up": 0.3, "down": 0.2, "power": 20, "kb": 0.25}]},
	"spitter": {"name": "Bile Root", "ai": "turret", "life": 195, "speed": 0.0, "turn": 0.0, "hw": 0.45, "hh": 1.2, "keep": 0.0,
		"gold": 1.2, "rig": "spitter", "can_elite": false, "kb_res": 1.0, "detect_back": 15.0, "detect_up": 3.0, "detect_down": 3.0,
		"skills": [{"id": "spit", "type": "shoot", "charge": 1.0, "cd": 1.7, "lock": 0.0, "reach": 12.5, "up": 1.5, "down": 1.5, "power": 18, "kb": 0.2, "speed": 0.3, "aimed": false, "both": true}]},
	"bellwarden": {"name": "The Bellwarden", "ai": "melee", "boss": true, "life": 2400, "speed": 0.95, "turn": 0.4, "hw": 0.8, "hh": 2.9, "keep": 2.2,
		"gold": 0.0, "rig": "boss", "can_elite": false, "kb_res": 1.0, "breach_res": 0.75, "detect_up": 12.0, "detect_down": 12.0, "detect_back": 30.0,
		"skills": [
			{"id": "toll", "type": "nova", "charge": 0.95, "cd": 6.5, "lock": 0.5, "reach": 16.0, "min": 5.5, "up": 5.0, "down": 2.0, "power": 13, "kb": 0.3, "both": true},
			{"id": "leap", "type": "leap", "charge": 0.6, "cd": 5.0, "lock": 0.55, "reach": 11.0, "min": 4.5, "up": 3.0, "down": 1.0, "power": 20, "kb": 0.5, "dist": 10.0, "height": 3.2, "quake": true},
			{"id": "slam", "type": "melee", "charge": 0.85, "cd": 3.4, "lock": 0.6, "reach": 3.8, "up": 2.0, "down": 0.3, "power": 24, "kb": 0.6, "quake": true},
			{"id": "sweep", "type": "melee", "charge": 0.62, "cd": 1.5, "lock": 0.45, "reach": 4.3, "up": 1.0, "down": 0.3, "power": 17, "kb": 0.5, "lunge": 0.25}]},
}

# Which creature plays each generator kind, per biome group.
const ROSTERS := {
	"undercroft": {"melee": "husk", "ranged": "archer", "charger": "ram", "flyer": "wisp", "bomber": "sapper", "shielder": "bulwark", "teleporter": "shade", "turret": "spitter"},
	"cistern": {"melee": "stalker", "ranged": "archer", "charger": "ram", "flyer": "wisp", "bomber": "sapper", "shielder": "bulwark", "teleporter": "shade", "turret": "spitter"},
	"foundry": {"melee": "husk", "ranged": "archer", "charger": "ram", "flyer": "wisp", "bomber": "sapper", "shielder": "bulwark", "teleporter": "shade", "turret": "spitter"},
}

static func def(id: String) -> Dictionary:
	return DEFS[id]

static func for_kind(group: String, kind: String) -> String:
	var r: Dictionary = ROSTERS.get(group, ROSTERS["undercroft"])
	return String(r.get(kind, "husk"))
