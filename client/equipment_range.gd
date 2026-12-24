# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Frozen AgentParameters.report, limited to the fitted kit. Sealed human grades
# belong to their controller and never enter the loadout calculation.
const RANGE_METERS := [0.0,3.0,12.0,25.0,35.0,55.0,85.0,120.0,190.0,300.0,450.0,700.0,1000.0]
const FIREARM_GRADES := {"Handgun":3.0,"Shotgun":3.0,"Assault Rifle":4.0,"Gatling Cannon":4.0,"Grenade Gun":5.6}
const FORM_REACH := {"Handgun":0.94,"Shotgun":0.82,"Assault Rifle":1.0,"Gatling Cannon":1.0,"Grenade Gun":1.0}
const METEOR_FORM := {"Handgun":0.76,"Assault Rifle":0.82,"Grenade Gun":1.0}
const BULLET_REACH := {"Asteroid":24.0,"Viper":29.0,"Hound":39.0,"Meteor":54.0}
const RIFLES := {"Egret":1100.0,"Lightning":260.0,"Ibis":400.0}

static func factor(rating: float, strength: float) -> float:
	var offset := rating - 6.0
	return 1.0 + strength * offset / (absf(offset) + 9.0)

static func distance_grade(meters: float) -> float:
	for i in range(1,RANGE_METERS.size()):
		if meters <= RANGE_METERS[i]:
			return i-1 + inverse_lerp(RANGE_METERS[i-1],RANGE_METERS[i],meters)
	return 12.0 + log(meters/1000.0)/log(1.5)

# The worker uses these two estimates during play. They do not rate the player.
static func field_ratings(stats: Dictionary) -> Array:
	return [roundi(1.0+stats.support*0.18+stats.skill*0.08),roundi(1.0+stats.skill*0.16)]

static func grade(build: Dictionary) -> int:
	var trion := float(build.stats.trion)
	var skill := float(build.stats.skill)
	var reach := 2.0 if "Scorpion" in build.main and "Scorpion" in build.sub else 0.0
	for hand in ["main","sub"]:
		var slots: Array = build[hand]
		if "Kogetsu" in slots and "Senku" in slots:
			reach = maxf(reach,distance_grade(15.0*factor(skill,0.80)))
		for index in slots.size():
			var chip: String = slots[index]
			var form: String = build[hand+"_forms"][index]
			var estimate := 0.0
			var limit := 0.0
			var offset := 0.0
			if not form.is_empty() and chip in BULLET_REACH:
				var neutral: float = BULLET_REACH[chip]*1.20*FORM_REACH[form]
				if chip == "Meteor": neutral *= METEOR_FORM[form]
				limit = neutral * (factor(trion,0.60) if chip == "Meteor" else 1.0)
				if build.has("fitting"):
					var physical := 0 if (hand == "main") == bool(build.main_on_left) else 1
					var shares: Array = build.fitting.gun_allocations[physical][index]
					limit *= 1.0+0.125*(int(shares[2])-4)
				estimate = FIREARM_GRADES[form]+2.0*log(limit/neutral)/log(2.0)
				offset = FIREARM_GRADES[form]-distance_grade(neutral)+0.5
			elif chip in RIFLES:
				limit = RIFLES[chip] * (factor(trion,0.90) if chip == "Egret" else 1.0)
				var speed := factor(trion,0.85) if chip == "Lightning" else 1.0
				estimate = minf(10.35,6.8+0.5*(minf(skill,9.0)-6.0)+0.8*clampf(skill-9.0,0.0,3.0))
				estimate += 1.4*log(limit/float(RIFLES[chip])*speed)/log(2.0)
			elif chip in BULLET_REACH:
				estimate = 4.0+clampf((trion-6.0)*0.18,-0.38,2.0)+clampf((skill-6.0)*0.08,-0.16,0.32)
				limit = BULLET_REACH[chip]*1.5*(factor(trion,0.60) if chip == "Meteor" else 1.0)
			elif chip in ["Kogetsu","Raygust","Scorpion"]:
				reach = maxf(1.0,reach)
				continue
			else:
				continue
			reach = maxf(reach,minf(estimate,distance_grade(limit)+offset))
	return roundi(reach)
