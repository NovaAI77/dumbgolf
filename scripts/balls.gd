class_name Balls
## The ball line-up. Each one flies its own way and has one trick per shot (Space while it's in the air).
## Models are res://models/ball_<id>.glb, full round balls. Any size works.
##   miss: how much a mistimed swing bends (1 if left out)   pull: rolls toward a nearby hole
##   dist: launch speed   bounce: how much it springs off the ground   wind: how much the wind pushes it
##   spin: how hard it can be steered   late: the trick still works after it has touched down

const LIST: Array[Dictionary] = [
	{"id": "classic", "name": "Tit-", "about": "Flies straighter", "trick": "Bite", "does": "lands and spins back",
		"color": Color(0.90, 0.91, 0.94), "dist": 1.0, "bounce": 0.9, "wind": 0.8, "spin": 1.0, "late": false, "miss": 0.45},
	{"id": "earth", "name": "Earth", "about": "Pulled into the hole", "trick": "Zero-G", "does": "gravity off for a moment",
		"color": Color(0.20, 0.45, 0.85), "dist": 0.97, "bounce": 0.9, "wind": 0.6, "spin": 0.8, "late": false, "pull": true},
]
