// GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
// Positive inside the remaining uniform, negative beyond the severed section.
// Bind-space coordinates and arm weights are baked with the original garment.
float trion_edge(vec2 bind_xy, float arm_weight, int piece, vec4 loss) {
    bool left = bind_xy.x<0.0;
    if ((piece==0 || piece==1) && arm_weight>0.49 && (left ? loss.x : loss.y)>0.5) {
        return bind_xy.y-1.225;
    }
    if (piece==2 && (left ? loss.z : loss.w)>0.5) {
        return bind_xy.y-0.654;
    }
    return 1.0;
}
