# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Append to existing choices so old saved indices keep their meaning.
const VIBES := ["Cool","Fun","Cute","Edgy","Sporty","Shy","Elegant","Laid-back","Studious","Bold"]
const PERSONAL := ["face","body","skin","hair","hair_tone","iris","frames"]
const OPTIONS := {
	"face":["Masculine 1","Feminine 1","Masculine 2","Feminine 2","Feminine 3","Masculine 3"],
	"body":["Masculine · regular","Masculine · lean","Masculine · solid","Feminine · slim","Feminine · athletic","Feminine · full"],
	"hair":["Short","Bob","Swept","Long","Twin tails","Side part","Bowl cut","Shoulder length","Low ponytail","Textured crop"],
	"hair_tone":["Original","Blue-black","Chestnut","Ash blond","Copper","Silver white","Golden blond","Wine red","Indigo","Rose pink"],
	"skin":["Porcelain","Warm beige","Honey","Bronze","Umber"],
	"iris":["Original","Dark brown","Amber","Clear blue","Jade","Violet","Crimson"],
	"frames":["None","Rectangular glasses","Rounded glasses","Slim glasses","Wraparound goggles","Aqua frames","Under-rim glasses"],
	"headwear":["None","Sports visor","Baseball cap","Backward cap","Newsboy cap","Earflap cap","Knit cap"],
	"comms":["None","Rear-band headphones","Overhead headphones","Neck headphones"],
	"cut":["Field jacket","Varsity","Long shell","Cross-panel","Suit and tie","Stand-collar tunic","Open blouson","Two-tone track jacket","Contoured bodysuit","Reinforced stealth suit"],
	"dye":["Azure","Pine","Ivory","Midnight blue","Crimson","Vermilion","Coral","Peach","Amber","Ochre",
		"Lemon","Olive","Lime","Fern","Mint","Seafoam","Turquoise","Sky","Cobalt","Indigo",
		"Lavender","Violet","Plum","Magenta","Rose","Sand","Chestnut","Slate","Graphite","Snow"],
}
const FACE_ORDER := [0,2,5,1,3,4]
const DYES := ["30889c","338264","d9e0ca","45628d","ac304a","d84732","f0776b","edaa8c","e3a12c","a57536",
	"e0d45a","78834a","a9c859","599751","77c9a2","8dc7bb","28afb3","77afd4","376bb1","5653a0",
	"b1a2ce","8864b8","794766","bc508f","d98ca5","c4ae87","885a49","768793","454b5a","edf2f2"]
