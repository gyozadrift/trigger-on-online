# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

const CHANNEL := 22.57
const WATER_Y := -4.15
# Survey stations (z, west waterline, east waterline). Width outside the
# Round 3 crop holds at the nearest observed section. The bridge masks z=6.
const SHORES := [
    Vector3(-260,-33.5,21.1),Vector3(-99,-33.5,21.1),Vector3(-84,-33.5,21.1),Vector3(-58,-33.5,21.1),Vector3(-50,-33.5,23.7),
    Vector3(-38,-33.5,27.1),Vector3(-30,-33.1,25.5),Vector3(-22,-33.3,21.3),
    Vector3(-2,-32.1,20.5),Vector3(14,-31.9,20.7),Vector3(26,-32.8,21.5),
    Vector3(38,-29.1,24.4),Vector3(50,-29.6,27.4),Vector3(62,-31.3,28.1),
    Vector3(78,-31.5,27.5),Vector3(94,-28.8,28.9),Vector3(110,-26.1,27.9),
    Vector3(122,-27.4,26.1),Vector3(130,-28.6,27.1),Vector3(146,-31.3,20.1),
    Vector3(158,-33.5,23.0),Vector3(170,-33.5,19.5),Vector3(182,-33.5,21.6),
    Vector3(198,-33.5,26.0),Vector3(415,-33.5,26.0)]
const CREST := 36.2
const PROFILE := [Vector2(0,-12.15),Vector2(6,-11.95),Vector2(13,-10.4),
    Vector2(18.4,-7.8),Vector2(20.7,-6.25),Vector2(CHANNEL,WATER_Y),
    Vector2(26.9,-1.63),Vector2(28.7,-1.63),Vector2(CREST,0)]
static var rows: Array[PackedVector3Array]=[]

static func _station(z: float) -> int:
    var lo:=0
    var hi:=SHORES.size()-1
    while hi-lo>1:
        var mid: int=(lo+hi)>>1
        if z<SHORES[mid].x: hi=mid
        else: lo=mid
    return lo

static func wet_bounds(z: float) -> Vector2:
    var i:=_station(z)
    var a: Vector3=SHORES[i]
    var b: Vector3=SHORES[i+1]
    var t:=clampf((z-a.x)/(b.x-a.x),0.0,1.0)
    return Vector2(lerpf(a.y,b.y,t),lerpf(a.z,b.z,t))

static func in_water(p: Vector2,level:=WATER_Y) -> bool:
    var limits:=wet_bounds(p.y) if level==WATER_Y else flood_bounds(p.y,level)
    return p.x>=limits.x and p.x<=limits.y

static func flood_bounds(z: float,level: float) -> Vector2:
    var edge:=wet_bounds(z)
    var rise:=clampf((level-WATER_Y)/(-1.63-WATER_Y),0,1)
    return edge.lerp(Vector2(_section_x(-26.9,edge),_section_x(26.9,edge)),rise)

static func channel_x(x: float,z: float) -> float:
    var edge:=wet_bounds(z)
    return ((x-edge.x)/(edge.y-edge.x)*2.0-1.0)*CHANNEL

# Map the reference bed, wet edge, walkway edges and crest to world x.
static func _section_x(q: float,edge: Vector2) -> float:
    if absf(q)<=CHANNEL:
        return lerpf(edge.x,edge.y,0.5+0.5*q/CHANNEL)
    var side:=signf(q)
    var wet:=edge.x if side<0 else edge.y
    var remaining:=CREST-absf(wet)
    var walk_width:=minf(1.8,remaining*0.43)
    var inner:=wet+side*((remaining-walk_width)*0.40)
    var outer:=inner+side*walk_width
    var u:=absf(q)
    if u<=26.9: return lerpf(wet,inner,(u-CHANNEL)/(26.9-CHANNEL))
    if u<=28.7: return lerpf(inner,outer,(u-26.9)/1.8)
    return lerpf(outer,side*CREST,(u-28.7)/(CREST-28.7))

static func prepare() -> void:
    if not rows.is_empty(): return
    for station: Vector3 in SHORES:
        var row:=PackedVector3Array()
        var edge:=Vector2(station.y,station.z)
        # The bridge reach and upstream bend are scoured to the original bed.
        # The broader downstream reach and the head of the map have gravel bars.
        var scour:=smoothstep(-99,-84,station.x)*(1.0-smoothstep(26,62,station.x))
        for k in range(1-PROFILE.size(),PROFILE.size()):
            var ref_: Vector2=PROFILE[absi(k)]
            var y:=ref_.y
            if y<WATER_Y:
                var bar:=WATER_Y-.92*(1.0-pow(ref_.x/CHANNEL,4))
                y=lerpf(bar,y,scour)
            row.append(Vector3(_section_x(signi(k)*ref_.x,edge),y,station.x))
        rows.append(row)

static func bed_height(x: float,z:=6.0) -> float:
    if absf(x)>=CREST: return 0.0
    prepare()
    var i:=_station(z)
    var a:=rows[i]
    var b:=rows[i+1]
    var t:=clampf((z-a[0].z)/(b[0].z-a[0].z),0.0,1.0)
    var lo:=0
    var hi:=a.size()-1
    while hi-lo>1:
        var mid: int=(lo+hi)>>1
        if x<lerpf(a[mid].x,b[mid].x,t): hi=mid
        else: lo=mid
    # Each strip has one diagonal. Select the same plane as the rendered mesh.
    var diag:=lerpf(a[hi].x,b[lo].x,t)
    var cross_section:=a if x<=diag else b
    var slope:=(cross_section[hi].y-cross_section[lo].y)/(cross_section[hi].x-cross_section[lo].x)
    return lerpf(a[hi].y,b[lo].y,t)+(x-diag)*slope

static func segment(start: Vector3,end: Vector3,river: bool,obstacle: Dictionary,include_water := false,water_level:=WATER_Y) -> Dictionary:
    if minf(start.y,end.y)>0.0001: return obstacle
    var delta:=end-start
    var best: float=obstacle.get("fraction",1.000001)
    var result:=obstacle
    if delta.y<0:
        for y: float in [0.0,water_level]:
            if y<0 and (not river or not include_water): continue
            var t:=(y-start.y)/delta.y
            if t<0.0 or t>1.0 or t>=best: continue
            var p:=start+delta*t
            if river and y==0 and absf(p.x)<CREST: continue
            if y<0:
                var wet:=flood_bounds(p.z,water_level)
                if p.x<wet.x or p.x>wet.y: continue
            best=t
            result={"position":p,"fraction":t,"normal":Vector3.UP}
    if not river or minf(start.x,end.x)>CREST or maxf(start.x,end.x)< -CREST: return result
    prepare()
    var xmin:=minf(start.x,end.x)-0.001
    var xmax:=maxf(start.x,end.x)+0.001
    var ymin:=minf(start.y,end.y)-0.001
    var ymax:=maxf(start.y,end.y)+0.001
    for i in range(_station(minf(start.z,end.z)),_station(maxf(start.z,end.z))+1):
        var a:=rows[i]
        var b:=rows[i+1]
        for k in a.size()-1:
            if minf(a[k].x,b[k].x)>xmax: break
            if maxf(a[k+1].x,b[k+1].x)<xmin: continue
            if maxf(maxf(a[k].y,a[k+1].y),maxf(b[k].y,b[k+1].y))<ymin or minf(minf(a[k].y,a[k+1].y),minf(b[k].y,b[k+1].y))>ymax: continue
            for half in 2:
                var u:=a[k] if half==0 else b[k+1]
                var v:=b[k] if half==0 else a[k+1]
                var w:=a[k+1] if half==0 else b[k]
                var normal:=(v-u).cross(w-u)
                var speed:=normal.dot(delta)
                if speed>=-0.000001: continue
                var t:=normal.dot(u-start)/speed
                if t<0 or t>1 or t>=best: continue
                var p:=start+delta*t
                if p.z<a[0].z-0.0001 or p.z>b[0].z+0.0001: continue
                var ratio:=(p.z-a[0].z)/(b[0].z-a[0].z)
                var mid:=lerpf(a[k+1].x,b[k].x,ratio)
                var left:=lerpf(a[k].x,b[k].x,ratio) if half==0 else mid
                var right:=mid if half==0 else lerpf(a[k+1].x,b[k+1].x,ratio)
                if p.x<left-0.0001 or p.x>right+0.0001: continue
                best=t
                result={"position":p,"fraction":t,"normal":normal.normalized()}
    return result
