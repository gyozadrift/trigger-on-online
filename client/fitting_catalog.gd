# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const SHOOTERS := ["Asteroid","Viper","Hound","Meteor"]
const HOUND_MODES := ["Seek","Late seek","Straight","Arc"]
const SNIPERS := ["Egret","Lightning","Ibis"]
const RANGED := SHOOTERS+SNIPERS
const BLADES := ["Kogetsu","Raygust","Scorpion"]
const ATTACKS := RANGED+BLADES
const DEFENSIVE := ["Shield","Escudo","Raygust"]
const FAMILIES := {
	"Attacker": BLADES,
	"Shooter": SHOOTERS,
	"Sniper": SNIPERS,
	"Defense": ["Shield","Escudo"],
	"Optional": ["Grasshopper","Spider","Bagworm","Bagworm Tag","Chameleon","Lead Bullet","Starmaker"],
	"Weapon options": ["Senku","Genyo","Thruster"]
}
const OPTION_HOSTS := {"Kogetsu":["Senku","Genyo"],"Raygust":["Thruster"],
	"Lightning":["Lead Bullet"],"Egret":["Lead Bullet"],"Ibis":["Lead Bullet"],
	"Hound":["Lead Bullet"],"Asteroid":["Lead Bullet"],"Viper":["Lead Bullet"],"Meteor":["Lead Bullet"]}
const HELP := {
	"Kogetsu": "Click to cut. With two blades, click both for a paired cut.\nRelease both. Clicking early restarts recovery.\nCtrl+click uses the selected Senku or Genyo option.",
	# Frozen trigger_catalog.gd:29's two lines, which hold online; this game's shield rule opens the second
	# so the Attacker page fits its list without scrolling, as frozen's.
	"Raygust": "The blade blocks on contact. Z (left) / C (right) switches forms.\nThe shield stays up. With Thruster fitted, Ctrl + click boosts either form.",
	"Scorpion": "Click to cut. Ctrl+click cuts with the long blade.\nUp close it splits: Split at Skill 4, Fan at Skill 8.\nCtrl+Z (left) or Ctrl+C (right) sends a Mole Claw under the floor.\nSkill strengthens shoulder blades and supported kicks.\nZ/C covers a wound or lost leg. Click to kick.\nTwo legs lost? Walk on supports. Roll at 8, master it at 9.\nWith two free Scorpions, click both buttons for Mantis.",
	"Asteroid": "Click to form, then click to fire straight.\nHold Ctrl when forming for a wider volley.",
	"Viper": "Aim at a rival for a side hit, or a wall to bend beyond it.\nClick to form, then click to fire the selected path.\nZ (left) or C (right) cycles paths. Ctrl mirrors the route.",
	"Hound": "Click to form, then click to fire. Ctrl + click targets by sight.\nTap Ctrl+Z (left) or Ctrl+C (right) for the next preset.\nHold it to set the bullets. Z or C cycles the pattern.",
	"Meteor": "Click to form, then click to launch. Direct hits deal extra damage.\nShoot a held, scattered or flying piece to detonate it.\nWith Lead Bullet, the burst coats exposed surfaces in a thin layer of lead.",
	"Egret": "More trion extends reach. Press F for the 4–16× scope.\nSupport the rifle with your other arm. Skill 9 allows one-handed fire.",
	"Lightning": "A light rifle you can fire one-handed while moving.\nMore trion increases shot speed. Press F for the fixed 3× side sight.",
	"Ibis": "A heavy rifle with a 4–8× scope. More trion pierces more layers.\nBoth arms are needed. Keep the other hand free of physical weapons.",
	# Frozen trigger_catalog.gd:38 line for line, with this game's Full Guard line and fixed-Shield rule.
	"Shield": "Hold to guard. Ctrl+click widens a panel or covers an ally.\nStack Shields for Full Guard.\nCtrl+Z (left) or Ctrl+C (right) switches panel and sphere.\nSphere is mobile, all-around and weakest. Z/C selects Fixed. Hold to brace.\nFixed: same upkeep, no moving or attacking.",
	"Escudo": "Click a floor or wall to raise a lasting barrier.\nEach wall costs trion. More trion extends placement range.",
	# Frozen trigger_catalog.gd:40 word for word: shot pads still break online (weapons.rs pad_break).
	"Grasshopper": "Click to launch. W follows aim, S reverses, A/D go sideways. Release WASD to go up.\nCtrl+click sets single-use pads for anyone. Shots break them.\nHold Z (left) or C (right) and scroll to turn that hand's latest pad.",
	"Spider": "Click two surfaces to string a wire.\nCtrl+click cancels. Higher trion sustains more wires.\nSkill 7 and Mobility 6 can ride a rival’s low wire by moving along it.",
	"Bagworm": "Masks your radar return while worn. You remain visible.\nSlowly drains trion. Click again or switch this hand to remove.",
	# Frozen trigger_catalog.gd:43.
	"Bagworm Tag": "Takes a whole bank. Masks radar from transfer and slowly drains trion.\nChameleon suspends the Tag. Your other bank stays available.",
	"Chameleon": "Click to turn invisible. Radar can still detect you.\nClick again to reappear and use other triggers.",
	"Senku": "Equip on the same hand as Kogetsu.\nHold Kogetsu and Ctrl+click to extend the blade.",
	"Genyo": "Equip on the same hand as Kogetsu.\nZ (left) or C (right) cycles the fitted options.\nSelect Genyo L or R, then Ctrl+click to bend the blade.",
	"Thruster": "Equip on the same hand as Raygust.\nCtrl+click to boost the blade or shield.\nLeave room to lunge. A point-blank boost can overshoot.\nWhile airborne, aim up or down. Skill allows sharper turns.",
	"Lead Bullet": "Select opposite a sniper rifle or any ordinary Shooter or Gunner bullet.\nShots pass through Shield and attach a weight without wounding.\nMeteor spreads a thin coating that flakes off as the target moves.\nWeighted Ibis is very slow and leaves the heaviest weight.",
	"Starmaker": "Select opposite Shooter or Gunner ammunition.\nDirect hits mark the struck part for your squad.\nMarks track through concealment for 30 s.\nLosing the marked part breaks its signal."
}

static func carries_lead(chip: String) -> bool:
	return "Lead Bullet" in OPTION_HOSTS.get(chip,[])

static func missing_blade_hosts(bank: Array) -> Dictionary:
	var missing := {}
	for blade: String in BLADES:
		if blade in bank: continue
		for option: String in OPTION_HOSTS.get(blade,[]):
			if option in bank: missing[option] = blade
	return missing

static func standard_set_issues(main_slots: Array,sub_slots: Array) -> PackedStringArray:
	var issues := PackedStringArray()
	for side in 2:
		var bank: Array = main_slots if side==0 else sub_slots
		var name_ := "Main" if side==0 else "Sub"
		if "Bagworm Tag" in bank:
			if bank.size()-bank.count("")!=1: issues.append(name_+" Tag clearance")
		elif not bank.any(func(chip): return chip in DEFENSIVE):
			issues.append(name_+" defense")
		var missing := missing_blade_hosts(bank)
		for option: String in missing:
			issues.append("%s %s for %s"%[name_,missing[option],option])
		var opposite: Array = sub_slots if side==0 else main_slots
		if "Lead Bullet" in bank and not opposite.any(carries_lead):
			issues.append(("Sub" if side==0 else "Main")+" carrier for Lead Bullet")
	if "Bagworm Tag" in main_slots and "Bagworm Tag" in sub_slots:
		issues.append("Free defensive bank")
	if "Bagworm" not in main_slots+sub_slots and "Bagworm Tag" not in main_slots+sub_slots:
		issues.append("Bagworm")
	if "Starmaker" in main_slots and not sub_slots.any(func(chip): return chip in SHOOTERS): issues.append("Sub bullet for Starmaker")
	if "Starmaker" in sub_slots and not main_slots.any(func(chip): return chip in SHOOTERS): issues.append("Main bullet for Starmaker")
	return issues

static func active_chip(chip: String) -> bool:
	return chip!="" and chip not in FAMILIES["Weapon options"]
