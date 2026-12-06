// Distorsión del etéreo para quien no es el vidente: su silueta hinchada como un vidrio acanalado,
// llena de franjas verticales finas y onduladas, paralelas o cada una a su aire, que refractan lo que
// hay detrás con un tinte leve. Se miden en metros desde el origen del cuerpo y no leen la malla.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, ambient_light_disabled, specular_disabled, fog_disabled;

#include "res://player/data/vision_depth.gdshaderinc"

uniform sampler2D screen_color : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D screen_depth : hint_depth_texture, filter_nearest, repeat_disable;

// Presencia, de 0 a 1: 0 no se ve y 1 es el destello del golpe.
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
// Cuánto tinte llevan las franjas, de 0 a 1.
uniform float color_amount : hint_range(0.0, 1.0) = 0.3;
// Destello del golpe en curso, de 0 a 1.
uniform float flash : hint_range(0.0, 1.0) = 0.0;
// Origen del cuerpo en el mundo, en metros: de donde se miden las franjas.
uniform vec3 body_origin = vec3(0.0);
// Metros que se hincha la silueta a lo largo de la normal, para que no calque la malla.
uniform float grow = 0.15;
// Metros entre franjas, a lo ancho del cuerpo visto desde la cámara.
uniform float stripe_spacing = 0.04;
// Ancho de la línea de cada franja, en fracción del espacio entre franjas.
uniform float stripe_width : hint_range(0.02, 0.5) = 0.14;
// Metros que se mecen las franjas a cada lado.
uniform float wave_amplitude = 0.05;
// Metros de alto de cada ondulación.
uniform float wave_length = 0.9;
// Ondulaciones por segundo que suben por el cuerpo.
uniform float wave_speed = 0.3;
// Parte de la ondulación que cambia despacio, de 0 a 1.
uniform float wave_variation : hint_range(0.0, 1.0) = 0.45;
// Cuánto comparten las franjas su ondulación, de 0 a 1: 1 paralelas, 0 cada una con la suya.
uniform float wave_coherence : hint_range(0.0, 1.0) = 0.5;
// Desvío máximo del fondo dentro de cada franja con intensidad 1, en espacios entre franjas.
uniform float refraction = 1.0;
// Separación de los canales en la refracción, en fracción del desvío.
uniform float dispersion : hint_range(0.0, 1.0) = 0.25;
// Sombreado de cada acanaladura con intensidad 1, de 0 a 1.
uniform float relief : hint_range(0.0, 1.0) = 0.3;
// Niveles de mipmap de desenfoque con intensidad 1.
uniform float blur = 0.5;
// Desaturación con intensidad 1, de 0 a 1.
uniform float desaturation : hint_range(0.0, 1.0) = 0.15;
// Brillo que suman las líneas con intensidad 1, de 0 a 1.
uniform float line_strength = 0.18;
// Brillo del velo de color sobre toda la silueta con intensidad y color 1, de 0 a 1.
uniform float veil_strength = 0.03;
// Franjas seguidas que comparten tono.
uniform float stripes_per_tone = 1.0;
// Primer tono de las franjas.
uniform vec3 tint_a : source_color = vec3(0.74, 0.45, 1.0);
// Segundo tono.
uniform vec3 tint_b : source_color = vec3(0.45, 1.0, 0.62);
// Tercer tono, si se usan tres.
uniform vec3 tint_c : source_color = vec3(1.0, 0.55, 0.82);
// Tonos que se alternan, de 1 a 3.
uniform int tint_count : hint_range(1, 3) = 2;
// Veces que se ensanchan las líneas en el destello.
uniform float flash_line_width = 1.3;
// Brillo del velo de color que suma el destello, de 0 a 1.
uniform float flash_glow = 0.025;
// Fracción del brillo de las líneas que queda sobre un fondo negro, de 0 a 1.
uniform float dark_tint : hint_range(0.0, 1.0) = 0.35;
// Ancho del borde que se desvanece, de 0 a 1 según lo de canto que se vea la superficie.
uniform float edge_softness : hint_range(0.01, 1.0) = 1.0;
// Presencia con la que la mezcla llega a ser completa, de 0 a 1.
uniform float full_blend_at : hint_range(0.01, 1.0) = 0.08;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float own_wave(float index, float up) {
	float phase = hash(vec2(index, 11.0));
	float stretch = wave_length * mix(0.55, 1.6, hash(vec2(index, 13.0)));
	float size = wave_amplitude * mix(0.4, 1.5, hash(vec2(index, 17.0)));
	float pace = wave_speed * mix(0.35, 1.7, hash(vec2(index, 19.0)));
	float drift = hash(vec2(index, 23.0));
	return size * (0.75 * sin(TAU * (up / stretch - TIME * pace + phase))
		+ 0.25 * sin(TAU * (up / (stretch * 2.7) + TIME * pace * 0.43 + drift)));
}

vec3 tone(float index) {
	float slot = mod(index, float(clamp(tint_count, 1, 3)));
	return slot < 0.5 ? tint_a : (slot < 1.5 ? tint_b : tint_c);
}

vec3 average_tone() {
	int count = clamp(tint_count, 1, 3);
	vec3 total = tint_a + (count > 1 ? tint_b : vec3(0.0)) + (count > 2 ? tint_c : vec3(0.0));
	return total / float(count);
}

vec2 keep_behind(vec2 uv, vec2 fallback, float own_depth, mat4 inv_projection) {
	float scene = -vision_view_position(screen_depth, uv, inv_projection).z;
	return scene + 0.05 < own_depth ? fallback : uv;
}

void vertex() {
	VERTEX += NORMAL * grow / max(length(MODEL_MATRIX[0].xyz), 0.0001);
}

void fragment() {
	vec3 node_view = (VIEW_MATRIX * vec4(body_origin, 1.0)).xyz;
	float plane_depth = max(-node_view.z, 0.1);
	vec3 on_plane = VERTEX * (-plane_depth / min(VERTEX.z, -0.0001));
	vec3 offset = (INV_VIEW_MATRIX * vec4(on_plane, 1.0)).xyz - body_origin;
	float across = dot(offset, normalize(INV_VIEW_MATRIX[0].xyz));
	float up = offset.y;

	float main_wave = sin(TAU * (up / wave_length - TIME * wave_speed));
	float slow_wave = sin(TAU * (up / (wave_length * 2.3) + TIME * wave_speed * 0.37
		+ across * 0.15));
	float swell = 1.0 + 0.3 * sin(TAU * (TIME * 0.07 + up * 0.21));
	float sway = wave_amplitude * swell * mix(main_wave, slow_wave, wave_variation);
	float spacing = max(stripe_spacing, 0.001);
	float stripe = (across + sway) / spacing;
	float pixel = fwidth(stripe);
	float detail = 1.0 - smoothstep(0.3, 0.65, pixel);

	float chaos = 1.0 - wave_coherence;
	int reach = min(int(ceil(chaos * 1.5 * wave_amplitude / spacing)) + 1, 8);
	float first = floor((across + wave_coherence * sway) / spacing);
	float left = -1.0e6;
	float right = 1.0e6;
	float nearest = 1.0e6;
	float line_index = first;
	for (int i = -reach; i <= reach + 1; i++) {
		float index = first + float(i);
		float own = chaos > 0.0 ? own_wave(index, up) : sway;
		float position = index * spacing - mix(own, sway, wave_coherence);
		float gap = across - position;
		if (gap >= 0.0) {
			left = max(left, position);
		} else {
			right = min(right, position);
		}
		if (abs(gap) < nearest) {
			nearest = abs(gap);
			line_index = index;
		}
	}
	left = left < -1.0e5 ? right - spacing : left;
	right = right > 1.0e5 ? left + spacing : right;
	float flute = max(right - left, 0.0001);
	float within = (across - left) / flute;
	float edge_gap = min(across - left, right - across) / spacing;
	float ridge = smoothstep(0.0, max(pixel * 1.5, 0.03), edge_gap);
	float lens = (1.0 - 2.0 * within) * ridge * detail;

	float own_depth = -VERTEX.z;
	float to_uv = 0.5 * PROJECTION_MATRIX[0][0] / plane_depth;
	float bend = lens * refraction * min(flute, 2.0 * spacing) * intensity * to_uv;
	vec2 uv = keep_behind(SCREEN_UV + vec2(bend, 0.0), SCREEN_UV, own_depth, INV_PROJECTION_MATRIX);
	vec2 uv_r = keep_behind(SCREEN_UV + vec2(bend * (1.0 + dispersion), 0.0), uv, own_depth,
		INV_PROJECTION_MATRIX);
	vec2 uv_b = keep_behind(SCREEN_UV + vec2(bend * (1.0 - dispersion), 0.0), uv, own_depth,
		INV_PROJECTION_MATRIX);
	float lod = blur * intensity;
	vec3 color = vec3(textureLod(screen_color, uv_r, lod).r, textureLod(screen_color, uv, lod).g,
		textureLod(screen_color, uv_b, lod).b);

	float luma = dot(color, vec3(0.299, 0.587, 0.114));
	color = mix(color, vec3(luma), desaturation * intensity);
	color *= 1.0 + relief * intensity * lens;

	float to_line = nearest / spacing;
	float half_width = 0.5 * stripe_width * mix(1.0, flash_line_width, flash);
	float sharp = 1.0 - smoothstep(half_width - pixel, half_width + pixel, to_line);
	float line = mix(2.0 * half_width, sharp, detail) * mix(0.55, 1.0, hash(vec2(line_index, 5.0)));
	vec3 tint = tone(floor(line_index / max(stripes_per_tone, 1.0)));
	vec3 line_tint = mix(vec3(0.85), tint, color_amount);
	float lit = mix(dark_tint, 1.0, clamp(luma * 3.0, 0.0, 1.0));
	color += line_tint * line * line_strength * intensity * lit;
	color += average_tone() * (veil_strength * color_amount * intensity + flash_glow * flash) * lit;

	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge = smoothstep(0.0, edge_softness, facing);
	ALBEDO = color;
	ALPHA = clamp(intensity / full_blend_at, 0.0, 1.0) * edge;
}
