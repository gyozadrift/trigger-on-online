# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends MultiMeshInstance3D

# A single batch follows the pieces released by a support failure. The
# simulation installs the final collidable rubble as soon as footing is lost.
const LIMIT := 256
const GRAVITY := 16.0
const SETTLE_TIME := 0.26

var pieces: Array[Dictionary] = []
var clock := 0.0

func _init() -> void:
	name = "Falling structure"
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = BoxMesh.new()
	multimesh.instance_count = LIMIT
	multimesh.visible_instance_count = 0
	set_process(false)

func release(box: AABB, tint: Color, ground_at: Callable, frame := Transform3D.IDENTITY) -> void:
	if pieces.size()>=LIMIT or not box.has_volume(): return
	# Break large walls and storey slabs along their long axes. Bound the
	# number of moving pieces even when several floors give way together.
	var cuts := Vector3i(clampi(ceili(box.size.x/4.0),1,4),clampi(ceili(box.size.y/3.6),1,3),clampi(ceili(box.size.z/4.0),1,4))
	# A storey-height shaft breaks onto the gallery beneath it even when
	# there is no room for the intact shaft to fall end-on.
	if maxf(box.size.x,box.size.z)<=1.0 and box.size.y>=2.0:
		cuts.y=3
	var size_ := box.size/Vector3(cuts)
	for y in cuts.y:
		for z in cuts.z:
			for x in cuts.x:
				if pieces.size()>=LIMIT:
					multimesh.visible_instance_count=LIMIT
					set_process(true)
					return
				var start := frame*(box.position+(Vector3(x,y,z)+Vector3.ONE*0.5)*size_)
				var initial: Basis=frame.basis
				var initial_box:=Transform3D(initial,Vector3.ZERO)*AABB(-size_*0.5,size_)
				var surface: float = ground_at.call(Vector3(start.x,start.y-initial_box.size.y*0.5+0.07,start.z))
				var seed_ := posmod(hash(start),101)
				var tilt := Vector3(0.07+float(seed_%9)*0.026,0.0,0.1+float(seed_%7)*0.032)
				if seed_%2==0: tilt.x=-tilt.x
				if seed_%3==0: tilt.z=-tilt.z
				var rotated := AABB(-size_*0.5,size_)
				rotated=Transform3D(Basis.from_euler(tilt)*initial,Vector3.ZERO)*rotated
				var drop := maxf(0,start.y-surface-rotated.size.y*0.5)
				if drop<0.10: continue
				var piece := {"start":start,"size":size_*0.985,"drop":drop,"tilt":tilt,"initial":initial,"born":clock,
					"flight":sqrt(2.0*drop/GRAVITY),"color":tint.darkened(float(seed_%6)*0.021),"half_height":rotated.size.y*0.5}
				var id := pieces.size()
				pieces.append(piece)
				multimesh.set_instance_transform(id,Transform3D(initial.scaled_local(piece.size),start))
				multimesh.set_instance_color(id,piece.color)
	if not pieces.is_empty():
		multimesh.visible_instance_count=pieces.size()
		set_process(true)

func _process(dt: float) -> void:
	clock+=dt
	for i in range(pieces.size()-1,-1,-1):
		var p := pieces[i]
		var age: float=clock-p.born
		if age>=p.flight+SETTLE_TIME:
			var last := pieces.size()-1
			if i!=last:
				pieces[i]=pieces[last]
				multimesh.set_instance_color(i,pieces[i].color)
				_draw_piece(i,pieces[i])
			pieces.pop_back()
		else:
			_draw_piece(i,p)
	multimesh.visible_instance_count=pieces.size()
	if pieces.is_empty(): set_process(false)

func _draw_piece(i: int,p: Dictionary) -> void:
	var age: float=clock-p.born
	var down := minf(0.5*GRAVITY*age*age,p.drop)
	var progress := down/float(p.drop)
	var center: Vector3=p.start-Vector3.UP*down
	var settle := clampf((age-float(p.flight))/SETTLE_TIME,0,1)
	var rotation: Vector3=p.tilt*progress
	var scale_: Vector3=p.size
	# Crumbling into the permanent rubble avoids leaving ghost cover. Squash
	# around the landing plane so fragments cannot hang at their release height.
	center.y-=settle*float(p.half_height)
	scale_*=maxf(0.005,1.0-settle)
	var basis: Basis=Basis.from_euler(rotation)*p.initial
	multimesh.set_instance_transform(i,Transform3D(basis.scaled_local(scale_),center))
