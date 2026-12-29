class_name Balls
## The ball line-up. Each one flies its own way and has one trick per shot (Space while it's in the air).
## A model at res://models/ball_<id>.glb is used when it exists; until then the screaming ball is tinted.
##   miss: how much a mistimed swing bends (1 if left out)   pull: rolls toward a nearby hole
##   dist: launch speed   bounce: how much it springs off the ground   wind: how much the wind pushes it
##   spin: how hard it can be steered   late: the trick still works after it has touched down

const LIST: Array[Dictionary] = [
	{"id": "screamer", "name": "Screamer", "about": "Good at everything", "trick": "Scream", "does": "screams itself further",
		"color": Color(1, 1, 1), "dist": 1.0, "bounce": 1.0, "wind": 1.0, "spin": 1.0, "late": false},
	{"id": "boinger", "name": "Boinger", "about": "Huge bounces", "trick": "Boing", "does": "jumps again",
		"color": Color(1.0, 0.50, 0.72), "dist": 0.98, "bounce": 2.0, "wind": 1.0, "spin": 1.0, "late": true},
	{"id": "boomer", "name": "Boomer", "about": "Heavy, ignores wind", "trick": "Kaboom", "does": "blasts itself forward",
		"color": Color(0.42, 0.38, 0.42), "dist": 0.96, "bounce": 0.7, "wind": 0.15, "spin": 0.6, "late": true},
	{"id": "dizzy", "name": "Dizzy", "about": "Spins like crazy", "trick": "Swerve", "does": "turns toward the flag",
		"color": Color(0.74, 0.58, 1.0), "dist": 0.98, "bounce": 1.0, "wind": 1.0, "spin": 2.6, "late": false},
	{"id": "gummy", "name": "Gummy", "about": "Sticks where it lands", "trick": "Splat", "does": "drops straight down",
		"color": Color(0.60, 1.0, 0.45), "dist": 0.95, "bounce": 0.0, "wind": 1.0, "spin": 0.8, "late": false},
	{"id": "floaty", "name": "Floaty", "about": "Skips across water", "trick": "Glide", "does": "hangs in the air",
		"color": Color(0.50, 0.85, 1.0), "dist": 0.98, "bounce": 1.2, "wind": 1.8, "spin": 1.0, "late": false},
	{"id": "classic", "name": "Tit-", "about": "Flies straighter", "trick": "Bite", "does": "lands and spins back",
		"color": Color(0.90, 0.91, 0.94), "dist": 1.0, "bounce": 0.9, "wind": 0.8, "spin": 1.0, "late": false, "miss": 0.45},
	{"id": "earth", "name": "Earth", "about": "Pulled into the hole", "trick": "Zero-G", "does": "gravity off for a moment",
		"color": Color(0.20, 0.45, 0.85), "dist": 0.97, "bounce": 0.9, "wind": 0.6, "spin": 0.8, "late": false, "pull": true},
]
