# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted

# Flights of the same riser count share one mesh across every floor and site.
# Its local width, climb and horizontal run are each one unit.
static func mesh(steps:int,timber:bool) -> ArrayMesh:
	var tool:=SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cube:=BoxMesh.new().get_mesh_arrays()
	var finish:=Color("b19373" if timber else "b4b7af")
	var riser:=Color("94775c" if timber else "989e9a")
	var nosing:=Color("695c50" if timber else "707d7c")
	for i in steps:
		var h:=1.0/steps
		var top:=h*(i+1)
		var depth:=1.0/steps
		var thick:=h*1.48
		var center:=Vector3(0,top-thick*0.5,(i+0.5)*depth)
		_box(tool,cube,Transform3D(Basis.from_scale(Vector3(1,thick,depth)),center),finish,riser)
		_box(tool,cube,Transform3D(Basis.from_scale(Vector3(0.97,0.002,depth*0.12)),Vector3(0,top+0.001,i*depth+depth*0.13)),nosing,nosing)
	# The centre stringer carries a continuous sloping handrail. Leave both
	# landings clear so an agent can turn across the full width there.
	var rail:=Color("775c46" if timber else "5c6c70")
	for z:float in [0.07,0.50,0.93]:
		var tread_top:=ceilf(z*steps)/steps
		var height:=0.54+z-tread_top
		_box(tool,cube,Transform3D(Basis.from_scale(Vector3(0.032,height,0.014)),Vector3(0.468,tread_top+height*0.5,z)),rail,rail)
	var span:=Vector3(0,0.92,0.92)
	var slope:=Basis.looking_at(span.normalized(),Vector3.UP).scaled_local(Vector3(0.047,0.024,span.length()))
	_box(tool,cube,Transform3D(slope,Vector3(0.468,1.04,0.50)),rail,rail)
	var result:=tool.commit()
	result.resource_name="Interior stair flight"
	return result

# A directly cut flight keeps the finish and nosing of each surviving tread.
# The rail is carried only over the surviving outer edge of those treads.
static func damaged(fragments:Array,pose:Transform3D,timber:bool) -> ArrayMesh:
	var tool:=SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cube:=BoxMesh.new().get_mesh_arrays()
	var inverse:=pose.affine_inverse()
	var steps:=fragments.size()
	var finish:=Color("b19373" if timber else "b4b7af")
	var riser:=Color("94775c" if timber else "989e9a")
	var nosing:=Color("695c50" if timber else "707d7c")
	var rail:=Color("775c46" if timber else "5c6c70")
	for i in steps:
		var top:=(i+1.0)/steps
		for part:AABB in fragments[i]:
			var box:=inverse*part
			_box(tool,cube,Transform3D(Basis.from_scale(box.size),box.get_center()),finish,riser)
			if absf(box.end.y-top)>0.002: continue
			var strip:=box.intersection(AABB(Vector3(-0.485,top-0.008,(i+0.07)/steps),Vector3(0.97,0.02,0.12/steps)))
			if strip.has_volume():
				strip.position.y=top
				strip.size.y=0.002
				_box(tool,cube,Transform3D(Basis.from_scale(strip.size),strip.get_center()),nosing,nosing)
			if box.position.x>0.465 or box.end.x<0.471: continue
			var start:=maxf(box.position.z,0.04)
			var end:=minf(box.end.z,0.96)
			if end-start<0.004: continue
			var z:=(start+end)*0.5
			var slope:=Basis.looking_at(Vector3(0,1,1).normalized(),Vector3.UP).scaled_local(Vector3(0.047,0.024,(end-start)*sqrt(2.0)))
			_box(tool,cube,Transform3D(slope,Vector3(0.468,0.54+z,z)),rail,rail)
			for post_z:float in [0.07,0.50,0.93]:
				if post_z<start or post_z>end: continue
				var height:=0.54+post_z-top
				_box(tool,cube,Transform3D(Basis.from_scale(Vector3(0.032,height,0.014)),Vector3(0.468,top+height*0.5,post_z)),rail,rail)
	return tool.commit()

static func _box(tool:SurfaceTool,cube:Array,pose:Transform3D,top:Color,edge:Color) -> void:
	var vertices:PackedVector3Array=cube[Mesh.ARRAY_VERTEX]
	var normals:PackedVector3Array=cube[Mesh.ARRAY_NORMAL]
	for i:int in cube[Mesh.ARRAY_INDEX]:
		tool.set_color(top if normals[i].y>0.5 else edge)
		tool.set_normal((pose.basis.inverse().transposed()*normals[i]).normalized())
		tool.add_vertex(pose*vertices[i])
