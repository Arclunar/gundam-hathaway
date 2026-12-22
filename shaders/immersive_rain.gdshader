shader_type spatial;
// 12-21 user: immersive rain streak. Each particle is drawn as a thin ribbon stretched along the drop's velocity
// RELATIVE TO THE CAMERA (what a lens with a 1/60 s shutter sees), so in fast flight drops become long streaks
// rushing at the canopy and in a hover they fall as short lines. Head bright, tail fading; lit by lightning.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec3 drop_vel = vec3(4.0, -11.0, 0.0);
uniform vec3 cam_vel = vec3(0.0);
uniform float shutter = 0.016;
uniform float width = 0.03;
uniform float min_len = 0.35;
uniform float max_len = 9.0;
uniform vec3 color : source_color = vec3(0.55, 0.6, 0.7);
uniform float opacity = 0.35;
uniform float flash = 0.0;
uniform float far_fade = 140.0;

varying float v_fade;

void vertex() {
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 rel = drop_vel - cam_vel;
	float speed = length(rel);
	vec3 axis = speed > 0.001 ? rel / speed : vec3(0.0, -1.0, 0.0);
	float len = clamp(speed * shutter, min_len, max_len);
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - center);
	vec3 side = cross(axis, to_cam);
	side = length(side) > 0.001 ? normalize(side) : vec3(1.0, 0.0, 0.0);
	float dist = distance(CAMERA_POSITION_WORLD, center);
	// a drop seen end-on (flying straight into it) is a dot, not a line: keep it visible but small
	float w = width * (1.0 + dist * 0.012);
	vec3 world = center + side * VERTEX.x * w * 2.0 + axis * VERTEX.y * len;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	v_fade = smoothstep(0.6, 2.5, dist) * (1.0 - smoothstep(far_fade * 0.6, far_fade, dist));
}

void fragment() {
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	float along = UV.y; // 0 = head (leading end), 1 = tail
	float a = across * across * mix(1.0, 0.15, along) * opacity * v_fade * COLOR.a;
	ALBEDO = color * (1.0 + flash * 5.0);
	ALPHA = clamp(a * (1.0 + flash * 1.5), 0.0, 1.0);
}
