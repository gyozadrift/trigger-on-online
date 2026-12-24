// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform vec4 squad : source_color;

void fragment() {
    // Dyed cloth and earcups carry a shade value. Hardware, piping and
    // cushioning retain their own material color in every squad palette.
    vec3 pigment = COLOR.rgb;
    if (!OUTPUT_IS_SRGB) {
        pigment = mix(pigment / 12.92, pow((pigment + .055) / 1.055, vec3(2.4)),
                      step(vec3(.04045), pigment));
    }
    ALBEDO = pigment * mix(vec3(1.), squad.rgb, COLOR.a);
    ROUGHNESS = .91;
}
