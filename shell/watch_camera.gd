# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends "res://battle_frontend/shoulder_camera.gd"

const FLY_SPEED := 15.0
const FAST_SPEED := 46.0
const EYE_CLEARANCE := 0.28

var view_mode := "overview"
var fly_keys := {}

func _notification(what: int) -> void:
    if what==NOTIFICATION_WM_WINDOW_FOCUS_OUT: fly_keys.clear()

func overview() -> void:
    # Frozen ArenaView._fit_audience_camera, within the live header and footer.
    projection = Camera3D.PROJECTION_ORTHOGONAL
    keep_aspect = Camera3D.KEEP_HEIGHT
    far = 900.0
    var bounds: Rect2 = world.walk_bounds
    var tilt := deg_to_rad(17.0)
    var back := Vector3(0,cos(tilt),sin(tilt))
    var up := Vector3(0,sin(tilt),-cos(tilt))
    var height := 50.0 if bounds.size.x>100.0 else 24.0
    for box: AABB in world.interiors: height = maxf(height,box.end.y+17.0)
    var frame := get_viewport().get_visible_rect().size
    var projected := bounds.size.y*cos(tilt)+height*sin(tilt)
    size = maxf(projected/0.875,bounds.size.x*frame.y/(frame.x*0.96))
    var middle := bounds.get_center()
    var focus := Vector3(middle.x,height*0.5,middle.y)+up*size*0.0375
    var distance := maxf(22.0,bounds.size.y*0.5*sin(tilt)+height+10.0)
    look_at_from_position(focus+back*distance,focus,Vector3.UP)
    view_mode = "overview"
    followed_id = -1
    fly_keys.clear()

func watch_agent(actor: Dictionary, turn_with_agent: bool) -> void:
    projection = Camera3D.PROJECTION_PERSPECTIVE
    var new_subject: bool = followed_id!=actor.id
    view_mode = "agent" if turn_with_agent else "orbit"
    fly_keys.clear()
    if new_subject:
        shoulder_side = -1.0 if actor.get("main_on_left",false) else 1.0
        call("reset",actor)
    if turn_with_agent or new_subject:
        yaw = atan2(actor.facing.x,-actor.facing.y)
        pitch = _agent_pitch(actor) if turn_with_agent else -0.17
    follow(actor,0.0)
    make_current()

func _agent_pitch(actor: Dictionary) -> float:
    return clampf(actor.get("aim_pitch",0.0)-0.08,MIN_PITCH,MAX_PITCH)

func follow_picture(actor: Dictionary, feet: Vector3, dt: float, snap := false) -> void:
    if view_mode=="agent":
        var weight := 1.0 if snap else 1.0-exp(-14.0*dt)
        yaw = lerp_angle(yaw,atan2(actor.facing.x,-actor.facing.y),weight)
        pitch = lerpf(pitch,_agent_pitch(actor),weight)
    follow(actor,dt,true)
    call("present",feet,Vector2.ZERO)

func visit(camera: Camera3D, screen: Vector2) -> bool:
    var start := camera.project_ray_origin(screen)
    var ray := camera.project_ray_normal(screen)
    var reach: float = world.clear_length(start,start+ray*camera.far)
    if reach >= camera.far: return false
    var point := start+ray*reach
    if not world.walk_bounds.has_point(Vector2(point.x,point.z)): return false
    var anchor := start+ray*maxf(0.0,world.distance(start,point,EYE_CLEARANCE)-0.06)
    var offset := Vector3(0,5.5,6.0)
    var desired := _fly_toward(anchor,anchor+offset)
    if desired.distance_to(point)<0.1: return false
    free_view(desired,0.0,-atan2(offset.y,offset.z))
    return true

func free_view(desired: Vector3, angle: float, tilt: float) -> void:
    projection = Camera3D.PROJECTION_PERSPECTIVE
    view_mode = "free"
    followed_id = -1
    fly_keys.clear()
    set_scope(false)
    fov = FIELD_FOV
    yaw = angle
    pitch = tilt
    global_position = desired
    _point_eye()
    make_current()

func rotate_view(delta: Vector2, sensitivity: float) -> void:
    if view_mode in ["free","orbit"]:
        call("look",delta*sensitivity)
        if view_mode=="free": _point_eye()

func flight_key(event: InputEventKey) -> void:
    if view_mode=="free":
        var code: Key = event.physical_keycode if event.physical_keycode!=KEY_NONE else event.keycode
        if code in [KEY_W,KEY_A,KEY_S,KEY_D,KEY_E,KEY_Q,KEY_SHIFT]:
            if event.pressed: fly_keys[code] = true
            else: fly_keys.erase(code)

func _point_eye() -> void:
    var front: Vector2 = call("forward")
    var dir := Vector3(front.x*cos(pitch),sin(pitch),front.y*cos(pitch))
    look_at(global_position+dir,Vector3.UP)

func fly(dt: float) -> void:
    var flat: Vector2 = call("movement",Vector2(int(fly_keys.has(KEY_D))-int(fly_keys.has(KEY_A)),
        int(fly_keys.has(KEY_S))-int(fly_keys.has(KEY_W))))
    var delta := Vector3(flat.x,int(fly_keys.has(KEY_E))-int(fly_keys.has(KEY_Q)),flat.y).limit_length()
    if delta==Vector3.ZERO: return
    delta *= dt*(FAST_SPEED if fly_keys.has(KEY_SHIFT) else FLY_SPEED)
    global_position = _fly_toward(global_position,global_position+delta)

func _fly_toward(start: Vector3, desired: Vector3) -> Vector3:
    var bounds: Rect2 = world.walk_bounds.grow(-EYE_CLEARANCE)
    desired.x = clampf(desired.x,bounds.position.x,bounds.end.x)
    desired.z = clampf(desired.z,bounds.position.y,bounds.end.y)
    var floor_y: float = maxf(FieldSurface.WATER_Y,FieldSurface.bed_height(desired.x,desired.z)) if world.stage_name=="Riverbank A" else world.street(desired.z)
    desired.y = clampf(desired.y,floor_y+EYE_CLEARANCE,110.0)
    var reach: float = world.distance(start,desired,EYE_CLEARANCE,true)
    if reach>=start.distance_to(desired): return desired
    return start.move_toward(desired,maxf(0.0,reach-0.03))
