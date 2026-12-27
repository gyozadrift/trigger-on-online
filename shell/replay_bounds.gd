# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
# Public city-walk data only. Limits match replay_bounds.py.
const BYTES := {"manifest":262144,"chunk":4194304,"frame":4194048,"world":1048576}
const DEPTH := {"manifest":10,"chunk":10,"frame":8,"world":6}
const FX := {"event":["siiipiisiiiii","siiipiisiiiiii"],"body":["iiiidd"],"worn":["iiiiwii"],
	"bank":["iiiipviii"],"guard":["iipdiiiii","iipdiiiiii"],"shot":["iipp","iippiii"],
	"escudo":["iipppii","iipppiii"],"pad":["ipiid"],"spad":["ippi"],"wire":["ippi"],"anchor":["ipi"],
	"seal":["iii"],"broken":["iii"]}

# Bound nesting before handing bytes to the engine JSON parser. Quoted names
# and escaped quotes do not open containers.
static func wire(bytes: PackedByteArray, kind: String) -> String:
	if bytes.size()>BYTES[kind]: return kind+"_large"
	var depth := 0
	var quoted := false
	var escaped := false
	var key_start := -1
	var item_start := -1
	var world := false
	for i in bytes.size():
		var ch := bytes[i]
		if quoted:
			if escaped: escaped = false
			elif ch==92: escaped = true
			elif ch==34: quoted = false
			continue
		if ch==34:
			quoted = true
		elif ch==91 or ch==123:
			depth += 1
			if kind=="chunk" and depth>9 and key_start>=0 and bytes[key_start]==123: return "world_depth" if world else "frame_depth"
			if depth>DEPTH[kind]: return kind+"_depth"
			if kind=="chunk":
				if depth==2: key_start = i
				if depth==3: world = i>=8 and bytes.slice(i-8,i).get_string_from_ascii()=='"world":'
				if depth==4 and world: item_start = i
		elif ch==93 or ch==125:
			if kind=="chunk":
				if depth==4 and world and i-item_start+1>BYTES.world: return "world_large"
				if depth==2 and i-key_start+1>BYTES.frame: return "frame_large"
			depth -= 1
			if depth<0: return kind+"_invalid"
	return "" if depth==0 and not quoted else kind+"_invalid"

static func number(x: Variant, low := -2147483647, high := 2147483647) -> bool:
	return (x is float or x is int) and x>=low and x<=high and floorf(x)==x

static func _vector(x: Variant, size: int) -> bool:
	if not x is Array or x.size()!=size: return false
	for n: Variant in x:
		if not number(n): return false
	return true

static func _rows(rows: Variant, width: int, limit := 8192, metres := false) -> bool:
	if not rows is Array or rows.size()>limit: return false
	for row: Variant in rows:
		if not row is Array or row.size()!=width: return false
		for n: Variant in row:
			if not (n is float or n is int) or not is_finite(n) or absf(n)>2147483647: return false
			if not metres and floorf(n)!=n: return false
	return true

static func _change(d: Dictionary) -> bool:
	for key in ["removed","cover_keys","rubble"]:
		if not _rows(d.get(key),6): return false
	if d.removed.size()!=d.cover_keys.size() or not _rows(d.get("ice"),2): return false
	for key in ["vault","roof"]:
		if not d.has(key): continue
		var pair: Variant = d[key]
		if not pair is Array or pair.size()!=2: return false
		if key=="vault":
			if not number(pair[0]) or not _rows(pair[1],6): return false
		elif not _vector(pair[0],6) or not _rows(pair[1],6,4096): return false
	if not d.has("rupture"): return true
	var r: Variant = d.rupture
	if not r is Dictionary or r.get("v")!=1 or not number(r.get("unit_id")) or not r.get("kind") is String: return false
	if not _vector(r.get("owner"),6) or not _vector(r.get("point_mm"),3): return false
	match r.get("op"):
		"destroyed": return _rows(r.get("rubble_m"),6,8192,true)
		"face":
			for k in ["opened_m","shell_m","equipment_m"]:
				if not _rows(r.get(k),6,8192,true): return false
			return number(r.get("prev")) and _rows(r.get("lost"),6) and _rows(r.get("furniture_m",[]),6,8192,true)
		"pane": return _vector(r.get("pane"),6)
		"ruined": return not r.has("fall_pivot_mm") or _vector(r.fall_pivot_mm,3)
		"moved": return _vector(r.get("shift_mm"),3) and _vector(r.get("from_mm"),3) and is_same(r.get("flying",true),true)
		"wear": return _rows([[r.get("wear"),r.get("integrity")]],2,1,true)
	return false

static func _world(item: Variant) -> bool:
	if not item is Array or item.is_empty() or not item[0] is String: return false
	if item[0]=="print": return _vector(item.slice(1),6)
	if item.size()!=2 or not item[1] is Dictionary or not number(item[1].get("id")): return false
	var d: Dictionary = item[1]
	match item[0]:
		"change": return _change(d)
		"shaft":
			for key in ["base","tip","pivot"]:
				if not _vector(d.get(key),3): return false
			if not d.get("parts") is Array or d.parts.size()>8192: return false
			for part in d.parts:
				if not part is Array or part.size()!=3 or not part[0] is String or not _vector(part.slice(1),2): return false
			return number(d.get("radius")) and _vector(d.get("owner"),6)
		"cable": return _rows(d.get("points"),3) and d.points.size()>=2 and number(d.get("width"))
		"door": return _vector(d.get("a"),3) and _vector(d.get("b"),3) and number(d.get("leaf")) and number(d.get("height")) and d.get("broken") is bool
	return false

# A Mole Claw: name, maker, hand, phase, exit, entrance, the blade's tick and lean, and once it is out its height.
# The exit and the tick are told once the exit is fixed; a lean of up to 20 degrees where there is a blade to come or out.
static func _claw(item: Array, count: int) -> bool:
	if item.size() not in [10,11] or not number(item[1]) or not number(item[2],0,count-1): return false
	if not number(item[3],0,1) or not number(item[4],0,3) or not (_vector(item[5],3) or item[5]==null and item[4]==0) or not _rows(item[6],3,16): return false
	if not number(item[7],0,108002) or not _vector(item.slice(8,10),2): return false
	var phase := int(item[4])
	if (item[7]>0)!=(phase>0) or sqrt(item[8]*item[8]+item[9]*item[9])>(343 if phase in [1,2] else 0): return false
	return (item.size()==11)==(phase==2) and (phase!=2 or number(item[10],0,1100))

# A hand's cut. A Senku adds its reach and line; a Scorpion where it leaves the body and its branches still out.
static func _cut(cut: Variant, chip: int) -> bool:
	if _vector(cut,8): return cut[6]!=1
	if _vector(cut,10): return chip==11 and cut[6]==3 and number(cut[8],0,3) and number(cut[9],0,7)
	return (_vector(cut,9) or _vector(cut,27)) and chip==10 and cut[6]==1 and number(cut[8],1,27000)

static func _effect(item: Variant, count: int) -> bool:
	if not item is Array or item.is_empty() or not item[0] is String: return false
	if item[0]=="claw": return _claw(item,count)
	var shapes: Array = FX.get(item[0],[])
	for spec: String in shapes:
		if item.size()!=spec.length()+1: continue
		for i in spec.length():
			var x: Variant = item[i+1]
			match spec[i]:
				"i":
					if not number(x): return false
				"s":
					if not x is String or x.length()>64: return false
				"d","p":
					if not _vector(x,2 if spec[i]=="d" else 3): return false
				"w","v":
					if not _rows(x,2 if spec[i]=="w" else 3,1024): return false
		if item[0]=="shot" and not number(item[2],0,22): return false
		if item[0] in ["guard","bank","seal","broken"] and not number(item[2],0,1): return false
		if item[0]=="seal" and not number(item[3],0,5): return false
		if item[0]=="broken" and not number(item[3],0,1): return false
		return number(item[2 if item[0]=="event" else 1],0,count-1)
	return false

static func frame_error(key: Variant) -> String:
	if not key is Dictionary or not number(key.get("tick"),1,54001) or not key.has("arms"): return "frame_invalid"
	if not key.get("fighters") is Array or key.fighters.size()<2 or key.fighters.size()>16: return "frame_invalid"
	for p: Variant in key.fighters:
		if not p is Array or p.size()!=4 or not _vector(p[0],3) or not _vector(p[1],2): return "frame_invalid"
		if not p[2] is String or p[2].is_empty() or p[2].length()>64 or not _vector(p[3],9): return "frame_invalid"
	var a: Variant = key.arms
	if a!=null:
		if not a is Dictionary or a.size()!=3 or not number(a.get("tick"),0,54001): return "frame_invalid"
		if not a.get("hands") is Array or a.hands.size()!=key.fighters.size(): return "frame_invalid"
		for pair: Variant in a.hands:
			if not pair is Array or pair.size()!=2: return "frame_invalid"
			for hand: Variant in pair:
				if not hand is Array or hand.size()!=8: return "frame_invalid"
				if not _vector(hand.slice(0,4)+hand.slice(5),hand.size()-1): return "frame_invalid"
				if not number(hand[0],0,22) or hand[1]!=0 or hand[2]!=0: return "frame_invalid"
				if hand[4]!=null and not _cut(hand[4],int(hand[0])): return "frame_invalid"
		if not a.get("fx") is Array or a.fx.size()>512: return "effect_invalid"
		for effect: Variant in a.fx:
			if not _effect(effect,key.fighters.size()): return "effect_invalid"
	if key.has("world"):
		if not key.world is Array or key.world.size()>8192: return "world_invalid"
		for item: Variant in key.world:
			if not _world(item): return "world_invalid"
	return ""

static func score(frame: Dictionary, teams: int, end: int) -> bool:
	if not frame.get("score") is Array or frame.score.is_empty() or frame.score.size()>80: return false
	var last := 0
	for row: Variant in frame.score:
		if not row is Array or row.size()!=4 or not number(row[0],last,end): return false
		if not _vector(row[1],teams) or not _vector(row[2],frame.fighters.size()): return false
		for tick in row[2]:
			if tick< -1 or tick>row[0]: return false
		if not row[3] is Array: return false
		if not row[3].is_empty():
			var note: Array = row[3]
			if note.size()!=4 or not number(note[0],1,row[0]) or not number(note[1],0,teams-1): return false
			if not number(note[2],0,2) or not number(note[3],-1,teams-1): return false
		last = int(row[0])
	return true

static func team_count(record: Dictionary) -> int:
	var seen := {}
	for i in record.teams.size():
		var row: Variant = record.teams[i]
		if not row is Dictionary or row.get("seat")!="fighter-%d"%(i+1) or not row.get("look") is Dictionary: return 0
		for field in ["squad","squad_ja","fighter","fighter_ja"]:
			if not row.get(field) is String or row[field].length()>96: return 0
		# Ordinary two-seat fixtures identify teams by seat.
		if not row.has("team") and (record.mode!="ordinary" or record.teams.size()!=2): return 0
		var team: Variant = row.get("team","squad-%d"%(i+1))
		if team not in ["squad-1","squad-2","squad-3","squad-4"]: return 0
		seen[team] = true
	for i in seen.size():
		if not seen.has("squad-%d"%(i+1)): return 0
	return seen.size()

static func manifest(m: Variant) -> bool:
	if not m is Dictionary or not m.get("map_id") is String or not number(m.get("terminal_tick"),1,54001): return false
	if not m.get("teams") is Array or m.teams.size()<2 or m.teams.size()>16: return false
	if not m.get("chunks") is Array or m.chunks.is_empty() or m.chunks.size()>1000: return false
	if not number(m.get("world_end_tick",1),1,m.terminal_tick): return false
	if not number(m.get("score_version"),1,1) or not number(m.get("chunk_version"),1,1): return false
	if m.map_id.begins_with("cityscape-d."):
		if not number(m.get("mall_layout"),1,1): return false
	elif m.has("mall_layout"): return false
	if not m.get("you") is String or m.get("mode") not in ["field-practice","ordinary","exhibition","seasonal"]: return false
	var count := team_count(m)
	if count<2: return false
	var world_count := 0
	for part in m.chunks:
		if not part is Dictionary or not number(part.get("world",0),0,245760): return false
		world_count += int(part.get("world",0))
	if world_count>262144: return false
	if m.mode=="field-practice": return not m.has("official_result")
	var result: Variant = m.get("official_result")
	if not result is Dictionary or not result.get("reason") is String or not result.get("scores") is Dictionary: return false
	var names := []
	for i in count:
		var alias := ("fighter-" if m.teams.size()==2 else "squad-")+str(i+1)
		if not number(result.scores.get(alias)): return false
		names.append(alias)
	var fighters := []
	for row in m.teams: fighters.append(row.seat)
	if not result.get("awards") is Array or result.awards.size()>17: return false
	for a: Variant in result.awards:
		if not a is Dictionary or a.get("seat") not in names or not number(a.get("tick"),1,m.terminal_tick): return false
		if not number(a.get("points")) or not a.get("kind") is String: return false
		if a.kind=="sole_survivor": continue
		if a.get("target",a.seat) not in fighters or (a.points!=0 and a.get("credited_seat",a.seat) not in fighters): return false
		if a.get("depletion","voluntary") not in ["impact","wound","voluntary"]: return false
	return true
