# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
extends RefCounted
# Wear on the original's streets, walls and roofs, and lit windows at night: lines added to
# the baked fields' own shaders. No model or texture is new, and nothing here lights or hides a fighter.
# A shader whose text is not the expected one keeps the original's look.

const SMOOTH := """
float worn_cell(vec2 p) {
	vec3 h = fract(vec3(p.xyx)*vec3(0.1031,0.1030,0.0973));
	h += dot(h,h.yzx+33.33);
	return fract((h.x+h.y)*h.z);
}
float worn_noise(vec2 p) {
	vec2 c = floor(p);
	vec2 t = smoothstep(vec2(0.0),vec2(1.0),fract(p));
	return mix(mix(worn_cell(c),worn_cell(c+vec2(1.0,0.0)),t.x),mix(worn_cell(c+vec2(0.0,1.0)),worn_cell(c+1.0),t.x),t.y);
}

void fragment() {"""

# Each shader by a line only it has, then the lines changed. Every line must be there exactly once.
const GROUND := ["uniform bool continuous_asphalt",[
	["\nvoid fragment() {",SMOOTH],
	["\tALBEDO = base;\n","""	{
		// Fades before it could shimmer in the distance.
		float near = 1.0-smoothstep(0.03,0.30,max(footprint.x,footprint.y));
		float broad = worn_noise(world*0.17)-0.5;
		if (finish>6.5) {
			if (base.g>base.r*1.03 && base.g>base.b*1.03) {
				float dry = smoothstep(0.55,0.85,worn_noise(world*0.29+7.3));
				base = mix(base,base*vec3(1.09,1.00,0.80),0.55*dry);
				base *= 1.0+0.20*broad+near*(0.16*(worn_noise(world*2.1)-0.5)+0.16*(worn_noise(world*vec2(13.0,7.0))-0.5));
			} else {
				base *= 1.0+0.10*broad+near*0.07*(worn_noise(world*1.9)-0.5);
			}
		} else if (finish<0.5) {
			// Mended squares.
			vec2 plot = world/vec2(7.3,5.1);
			vec2 inside = abs(fract(plot)-0.5)*vec2(7.3,5.1);
			vec2 reach = vec2(0.7,0.5)+vec2(1.7,1.1)*worn_cell(floor(plot)+4.1);
			vec2 soft = max(footprint,vec2(0.02));
			vec2 cover = 1.0-smoothstep(reach-soft,reach+soft,inside);
			float mended = cover.x*cover.y*step(0.80,worn_cell(floor(plot)+1.7));
			base *= 1.0+0.14*broad+near*0.10*(worn_noise(world*vec2(1.1,0.7))-0.5)-0.15*mended;
		} else if (finish<2.5) {
			base *= 1.0+0.12*broad+near*0.09*(worn_noise(world*1.4)-0.5);
		}
	}
	ALBEDO = base;
"""]]]
const WALLS := ["uniform sampler2D merchant_windows",[
	["varying vec3 local_m;","uniform float evening = 0.0;\nvarying vec3 local_m;"],
	["\nvoid fragment() {",SMOOTH],
	["		tint=mix(tint,mix(COLOR.rgb,steel,0.22),pier*0.84)*(1.0-rebate*0.21);\n","""		tint=mix(tint,mix(COLOR.rgb,steel,0.22),pier*0.84)*(1.0-rebate*0.21);
		{
			float near = (1.0-smoothstep(0.03,0.16,max(aa.x,aa.y)))*(1.0-pane);
			vec2 q = p+vec2(variation*3.7,float(face)*11.3);
			tint *= 1.0+(1.0-pane)*0.10*(worn_noise(q*0.31)-0.5);
			// Rain has run down from the sills, and splashed the foot of the wall.
			float under = low.y-cell.y;
			float run = step(0.0,under)*(1.0-smoothstep(0.1,1.3,under))*step(inset-0.1,cell.x)*step(cell.x,high.x+0.1);
			tint *= 1.0-near*0.10*run*smoothstep(0.50,0.85,worn_noise(vec2(q.x*6.5,q.y*0.5)));
			tint *= 1.0-near*0.11*(1.0-smoothstep(0.2,1.2,p.y))*worn_noise(q*vec2(1.7,2.9));
			// A window painted on a wall may have its lamp on. An opening or a real pane never has.
			bool shop = front && (style==5 || (style==1 && p.y<3.05 && merchant<5.5));
			float lamp = evening*pane*step(0.70,worn_cell(bay_id+vec2(variation*1.3,float(face)*7.0)));
			if (physical<0.5 && breached<0.5 && !shop) {
				EMISSION = lamp*mix(vec3(0.62,0.40,0.17),vec3(0.70,0.55,0.32),room)*(0.62+0.38*smoothstep(low.y,high.y,cell.y))*(1.0-0.75*mullion);
			}
		}
"""]]]
const ROOFS := ["float soffit",[
	["\nvoid fragment() {",SMOOTH],
	["		tint *= 0.97+fade*(0.07*sin(tile.x*6.283)-0.14*seam);\n","""		tint *= 0.97+fade*(0.07*sin(tile.x*6.283)-0.14*seam);
		tint *= 1.0+fade*0.13*(worn_cell(floor(tile+vec2(0.0,0.5)))-0.5)+0.14*(worn_noise(uv_m.xz*0.45)-0.5);
"""]]]

# Once a field is loaded. The shaders belong to the field, so another match may want them plain again.
static func dress(scenery: Node3D, wanted: bool) -> void:
	for shader: Shader in shaders(scenery):
		if not shader.has_meta("plain"): shader.set_meta("plain",shader.code)
		var code: String = shader.get_meta("plain")
		if wanted:
			for paint: Array in [GROUND,WALLS,ROOFS]:
				if code.contains(paint[0]): code = changed(code,paint[1])
		if shader.code!=code: shader.code = code

static func changed(code: String, lines: Array) -> String:
	# The file may have been saved with either line ending.
	var out := code.replace("\r\n","\n")
	for line: Array in lines:
		if out.count(line[0])!=1:
			push_warning("Unexpected field shader, left as it was")
			return code
		out = out.replace(line[0],line[1])
	return out

# With each condition: windows are lit at night only.
static func light_windows(scenery: Node3D, night: bool) -> void:
	for paint: ShaderMaterial in paints(scenery):
		if paint.shader.code.contains("uniform float evening"): paint.set_shader_parameter("evening",1.0 if night else 0.0)

static func paints(scenery: Node3D) -> Array:
	var found := {}
	for part in scenery.find_children("*","GeometryInstance3D",true,false):
		if part.material_override is ShaderMaterial: found[part.material_override] = true
		var mesh: Mesh = part.mesh if part is MeshInstance3D else (part.multimesh.mesh if part is MultiMeshInstance3D and part.multimesh else null)
		if mesh:
			for i in mesh.get_surface_count():
				if mesh.surface_get_material(i) is ShaderMaterial: found[mesh.surface_get_material(i)] = true
	return found.keys().filter(func(paint: ShaderMaterial) -> bool: return paint.shader!=null)

static func shaders(scenery: Node3D) -> Array:
	var found := {}
	for paint: ShaderMaterial in paints(scenery): found[paint.shader] = true
	return found.keys()
