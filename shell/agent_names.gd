# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Authored spellings for the game's fictional recruits. Pool keys are stable across locales.
const GIVEN := {
	"Akira":"晶", "Aya":"彩", "Chihiro":"千尋", "Daichi":"大地", "Ema":"絵麻", "Fumika":"文香",
	"Haru":"春", "Hina":"陽菜", "Hiroto":"大翔", "Itsuki":"樹", "Kaede":"楓", "Kei":"圭",
	"Koharu":"小春", "Mai":"舞", "Makoto":"真琴", "Minato":"湊", "Mio":"澪", "Nao":"奈緒",
	"Riku":"陸", "Rin":"凛", "Sora":"空", "Takumi":"拓海", "Yui":"結衣", "Yuto":"悠斗"
}
const FAMILY := {
	"Akiyama":"秋山", "Mizuno":"水野", "Kohara":"小原", "Seto":"瀬戸", "Morita":"森田", "Hayase":"早瀬",
	"Fujita":"藤田", "Ueda":"上田", "Ishii":"石井", "Naruse":"成瀬", "Takeda":"武田", "Mori":"森",
	"Hoshino":"星野", "Sano":"佐野", "Ogawa":"小川", "Maki":"牧", "Fukuda":"福田", "Igarashi":"五十嵐",
	"Inoue":"井上", "Kaneko":"金子", "Kawakami":"川上", "Kimura":"木村", "Kobayashi":"小林", "Matsuda":"松田",
	"Nishida":"西田", "Okada":"岡田", "Sakai":"酒井", "Uchida":"内田", "Sakurai":"桜井"
}
# Base names of Kanagawa towns (without the administrative 町 suffix).
# https://www.pref.kanagawa.jp/docs/ie2/cnt/f530001/p780102.html
const TOWNS := {
	"Aikawa":"愛川", "Hakone":"箱根", "Hayama":"葉山", "Kaisei":"開成", "Manazuru":"真鶴",
	"Matsuda":"松田", "Nakai":"中井", "Ninomiya":"二宮", "Oi":"大井", "Oiso":"大磯",
	"Samukawa":"寒川", "Yamakita":"山北", "Yugawara":"湯河原"
}

static func japanese() -> bool:
	return TranslationServer.get_locale().get_slice("_",0)=="ja"

# The service marks a bot's name " [Bot]", in Japanese " [AI]". Before 0.2.0 it was " [AI]" in both.
# Only a person's look has a face, and a person's name may end in anything.
static func marked(name: String, look: Dictionary, ja: bool) -> String:
	return name if ja or look.has("face") or not name.ends_with(" [AI]") else name.trim_suffix(" [AI]")+" [Bot]"

static func family(key: String) -> String:
	return FAMILY.get(key,key) if japanese() else key

static func town(key: String) -> String:
	return TOWNS.get(key,key) if japanese() else key

static func component(agent: Dictionary, field: String) -> String:
	var raw: String = agent[field]
	if not is_same(agent.get("generated_"+field),raw) or not japanese(): return raw
	return GIVEN.get(raw,raw) if field=="first_name" else FAMILY.get(raw,raw)

static func full_name(agent: Dictionary) -> String:
	var given := component(agent,"first_name")
	var surname := component(agent,"last_name")
	return surname+" "+given if japanese() else given+" "+surname

# A squad's own name out of `Branch-n (Family Squad)`, Japanese 「町-n（家族隊）」. A generated squad has no more than that.
static func squad_short(squad: String) -> String:
	for pair: Array in [[" (",")"],["（","）"]]:
		var at := squad.find(pair[0])
		if at>0 and squad.ends_with(pair[1]): return squad.substr(at+pair[0].length()).trim_suffix(pair[1])
	return squad

# What marks each squad where its whole name has no room: its own name, whole where two squads share that.
static func squad_tags(squads: Array) -> Array:
	var short := squads.map(func(squad: String) -> String: return squad_short(squad))
	return range(squads.size()).map(func(i: int) -> String: return squads[i] if short.count(short[i])>1 else short[i])

# A name in an open list (18 px, as ui._style_popup sets it). The list widens to its longest item, past its
# page, so a name too wide ends in an ellipsis there and the item's tooltip tells it in full.
static func list_item(control: OptionButton, caption: String, font: Font) -> void:
	var shown := fit("%s",[caption],font,18,control.size.x-48.0)
	control.add_item(shown)
	if shown != caption:
		control.set_item_tooltip(control.item_count-1,caption)

static func listed(control: OptionButton, index: int) -> String:
	var full := control.get_item_tooltip(index)
	return full if full != "" else control.get_item_text(index)

# A line with typed names in it. When it is too wide its longest names give way,
# so that the words around them stay.
static func fit(words: String, names: Array, font: Font, px: int, width: float) -> String:
	var most := 0
	for typed: String in names: most = maxi(most,typed.length())
	var line := words % names
	while most>4 and font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>width:
		most -= 1
		line = words % names.map(func(typed: String) -> String: return typed if typed.length()<=most else typed.left(most-1)+"…")
	return line
