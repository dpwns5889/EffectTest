shader_type spatial;
render_mode unshaded, fog_disabled;
// 화면 전체 후처리: 깊이가 크게 바뀌는 곳은 어둡게(외곽선), 면이 꺾이는 곳은 밝게(모서리 빛).

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D normal_tex : hint_normal_roughness_texture, filter_nearest;
uniform float depth_threshold = 0.4; // 월드 단위
uniform float normal_threshold = 0.2;
uniform float outline_dark = 0.45;
uniform float edge_bright = 1.4;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float lin_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, d, 1.0);
	return -v.z / v.w;
}

vec3 view_normal(vec2 uv) {
	return normalize(texture(normal_tex, uv).xyz * 2.0 - 1.0);
}

void fragment() {
	vec2 px = 1.0 / VIEWPORT_SIZE;
	vec3 col = texture(screen_tex, SCREEN_UV).rgb;
	float d = lin_depth(SCREEN_UV, INV_PROJECTION_MATRIX);
	vec3 n = view_normal(SCREEN_UV);
	vec2 offs[4] = { vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0) };
	bool outline = false;
	bool crease = false;
	float dd[4];
	for (int i = 0; i < 4; i++) {
		dd[i] = lin_depth(SCREEN_UV + offs[i] * px, INV_PROJECTION_MATRIX) - d;
	}
	for (int i = 0; i < 4; i++) {
		vec2 uv2 = SCREEN_UV + offs[i] * px;
		// 반대쪽 이웃으로 경사를 빼서, 비스듬한 평면(눕힌 바닥)은 외곽선으로 치지 않는다
		float bend = dd[i] + dd[i ^ 1];
		if (dd[i] > depth_threshold && bend > depth_threshold) {
			outline = true; // 이웃이 훨씬 멀다 = 이 픽셀이 물체 가장자리
		} else if (abs(bend) < depth_threshold) {
			vec3 nn = view_normal(uv2);
			// 한쪽 면만 밝혀 1픽셀 선이 되도록 방향 편향을 준다
			if (1.0 - dot(n, nn) > normal_threshold && dot(n - nn, vec3(1.0)) > 0.0) {
				crease = true;
			}
		}
	}
	if (outline) {
		col *= outline_dark;
	} else if (crease) {
		col *= edge_bright;
	}
	ALBEDO = col;
}
