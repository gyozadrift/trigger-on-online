# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends MultiMeshInstance3D

const LIFE := preload("res://battle_frontend/field_conditions.gd").PRINT_LIFE

func _ready() -> void:
	var sole:=SphereMesh.new()
	sole.height=0.023
	sole.radius=0.11
	sole.rings=3
	sole.radial_segments=8
	var ink:=StandardMaterial3D.new()
	ink.vertex_color_use_as_albedo=true
	ink.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	ink.roughness=1.0
	sole.material=ink
	multimesh=MultiMesh.new()
	multimesh.transform_format=MultiMesh.TRANSFORM_3D
	multimesh.use_colors=true
	multimesh.mesh=sole
	cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func display(prints: Array,clock: float) -> void:
	if multimesh.instance_count<prints.size():
		multimesh.instance_count=ceili(prints.size()/128.0)*128
	multimesh.visible_instance_count=prints.size()
	for i in prints.size():
		var mark: Dictionary=prints[i]
		var axis:=Basis(Vector3.UP,atan2(mark.dir.x,mark.dir.y))*Basis.from_scale(Vector3(0.71,1.0,1.27))
		var place:=Vector3(mark.pos.x,mark.feet+0.085,mark.pos.y)
		multimesh.set_instance_transform(i,Transform3D(axis,place))
		multimesh.set_instance_color(i,Color(0.22,0.30,0.34,0.89*(1.0-smoothstep(LIFE*0.55,LIFE,clock-mark.born))))
