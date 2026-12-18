shader_type spatial;
render_mode blend_mix, depth_draw_never, depth_test_disabled, cull_front, unshaded, shadows_disabled, fog_disabled;

// RGB is the outward density gradient, A is coverage. Both are linear data.
uniform sampler3D density_volume : repeat_enable, filter_linear;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec4 tint : source_color = vec4(0.17,0.2,0.31,0.95);
uniform vec3 shade_color : source_color = vec3(0.05,0.06,0.12);
uniform vec3 sun_dir = vec3(0.35,0.62,0.70);
uniform vec3 light_color : source_color = vec3(1.0);
uniform vec3 air_color : source_color = vec3(0.03,0.045,0.085);
uniform float air_density = 0.000048;
uniform float drift = 0.0;
varying vec3 point;
varying flat vec3 eye;
varying flat vec3 span;
varying flat vec3 offset;

void vertex() {
    point = VERTEX;
    vec3 center = MODEL_MATRIX[3].xyz;
    span = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
    eye = (INV_VIEW_MATRIX[3].xyz - center) / span;
    offset = fract(center * 0.00073) + vec3(drift,0.0,drift*0.4);
}

void fragment() {
    // Clip the analytic chord against opaque geometry, including while inside.
    vec3 ray = normalize(point-eye);
    float b = dot(eye,ray);
    vec3 closest = eye - b*ray;
    float h2 = 0.25-dot(closest,closest);
    if (h2 <= 0.0) {discard;}
    float h = sqrt(h2);
    float front = max(0.0,-b-h);
    float back = h-b;
    float metres = length(ray*span);
    float depth = textureLod(scene_depth,SCREEN_UV,0.0).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
    depth = depth*2.0-1.0;
#endif
    vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV*2.0-1.0,depth,1.0);
    back = min(back,length(scene.xyz)/max(abs(scene.w),0.000001)/metres);
    if (back <= front) {discard;}

    vec3 mid = eye + ray*((front+back)*0.5);
    vec3 wing = ray*((back-front)*0.29);
    vec3 coord = mid*1.34 + offset;
    vec4 core = texture(density_volume,coord);
    vec4 near_lobe = texture(density_volume,coord-wing*1.34);
    vec4 far_lobe = texture(density_volume,coord+wing*1.34);
    vec4 field = core*0.46 + near_lobe*0.34 + far_lobe*0.20;
    float r2 = dot(mid,mid)*4.0;
    float edge = 1.0-smoothstep(0.55,0.96,r2);
    float coverage = smoothstep(0.06,0.62,field.a+0.25-0.69*r2);
    float thickness = (back-front)*min(metres/1600.0,1.6);
    float opacity = edge*(1.0-exp2(-4.8*coverage*thickness));
    vec3 normal = normalize((mid-wing)*1.6+(field.rgb-0.5)*1.65+vec3(0.0,0.08,0.0));
    float sun = clamp(dot(normal,sun_dir)*0.5+0.5,0.0,1.0);
    float silver = pow(max(dot(ray*span/metres,sun_dir),0.0),8.0)*(1.0-opacity);
    float illumination = 0.10+0.52*sun*sun+0.26*(mid.y+0.5)+0.17*field.a;
    vec3 color = mix(shade_color*0.58,tint.rgb*mix(vec3(1.0),light_color,0.24),illumination);
    float distance_m = front*metres;
    float haze = min(0.48,1.0-exp2(-distance_m*air_density));
    ALBEDO = mix(color+tint.rgb*silver*0.72,air_color,haze);
    ALPHA = opacity*tint.a*(1.0-smoothstep(38000.0,62000.0,distance_m));
}
