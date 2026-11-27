#version 320 es
// 液态玻璃的边缘透镜折射（backdrop displacement）。
//
// 用法：`BackdropFilter(filter: ImageFilter.shader(<本文件编译产物>))`。
// 引擎约定（dart:ui ImageFilter.shader）：
//   * 第一个 uniform 必须是 `vec2`，由引擎写入滤镜输入的像素尺寸；
//   * 第一个 sampler2D 由引擎绑定为滤镜输入 —— 在 BackdropFilter 下就是背后内容。
//   * 其余 uniform 由 Dart 侧按名字写入（见 liquid_glass_shaders.dart 的契约测试）。
//
// 视觉模型：玻璃是有厚度的透镜。圆角面板把背后内容整体轻微放大，越靠边缘弯折
// 越强并带色散；同时把采到的颜色「提纯」并做亮度位移 —— 通透感主要来自这一步，
// 只弯折不提纯就只是糊了一层。

#include <flutter/runtime_effect.glsl>

// 引擎写入：滤镜输入尺寸（设备像素）。
uniform vec2 u_size;
// 引擎绑定：滤镜输入（背后内容）。
uniform sampler2D u_texture;

// 面板圆角半径（设备像素）。
uniform float u_radius;
// 边缘折射带宽度（设备像素）：band 内折射量由 0 平滑上升到最大。
uniform float u_band;
// 最大位移量（设备像素）。
uniform float u_strength;
// 色散宽度（**设备像素**，按 rim 加权）。必须按绝对像素算，不能按位移的倍数：位移
// 本身有几十像素，倍数式色散会在面板两端拉出几十像素的彩色带 —— 一端暖粉、一端发绿，
// 就是「花花绿绿的玻璃」。真实玻璃的色差只有几个像素。
uniform float u_chromatic;
// 整体薄透镜放大比例（0 表示关闭）。
uniform float u_magnify;
// 饱和度倍率：1 原样，>1 把背后的颜色提纯透出（权重随 rim 增强）。
uniform float u_saturation;
// 亮度位移（可为负：浅色玻璃要烟灰，不要白药丸）。
uniform float u_lift;
// 边缘额外柔化半径（texel），0 关闭。
uniform float u_frost;
// 明度自适应强度（>= 0）：把采到的颜色往 `u_pivot` 那个明度上拉。
// 这是**双向**的 —— 背后比目标暗就往白里提（深色玻璃才不会变成黑板、浅色玻璃才
// 透得出来），比目标亮就往黑里压（白底上的字才压得住）。苹果的 Adaptivity 说的
// 是这块材质自己找平衡，而不是全局换一套色。
uniform float u_adapt;
// 自适应的目标明度（0~1）。
uniform float u_pivot;
// 镜面高光强度（0 关闭）：同时驱动高光斑与边缘菲涅尔提亮。
uniform float u_spec;
// 光源方向（切空间 xy，z 由长度补出）。固定光源 + 随曲率走的法线，高光才不像贴上去的。
// 拆成两个标量：dart:ui 的 FragmentShader 只给了 getUniformFloat 这一条稳定通道。
uniform float u_light_x;
uniform float u_light_y;

out vec4 frag_color;

// 圆角矩形带符号距离：内部为负，边界为 0。
float sd_round_box(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

// 圆角矩形的外法线（距离场的梯度）。
vec2 round_box_normal(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  const float eps = 1e-5;
  if (max(q.x, q.y) > 0.0) {
    // 圆角区域：梯度指向圆心外侧。
    return normalize(max(q, vec2(0.0)) + vec2(eps));
  }
  // 直边区域：梯度沿主轴。
  return q.x > q.y ? vec2(sign(p.x), 0.0) : vec2(0.0, sign(p.y));
}

// 引擎把隐式绑定的 backdrop sampler 固定为 NEAREST（flutter/flutter#188365），
// UV 一旦被弯折，高对比边缘就会阶梯化，因此采样必须自己做工比重建。
// radius 同时充当边缘柔化量（1 = 纯双线性重建）。
vec4 sample_blurred(vec2 uv, vec2 texel, float radius) {
  vec2 o = texel * 0.5 * max(radius, 1.0);
  return (
    texture(u_texture, uv + vec2(-o.x, -o.y)) +
    texture(u_texture, uv + vec2(o.x, -o.y)) +
    texture(u_texture, uv + vec2(-o.x, o.y)) +
    texture(u_texture, uv + vec2(o.x, o.y))
  ) * 0.25;
}

// 玻璃对采到颜色的再加工：整体提纯 + 往目标明度收拢的自适应。
//
// 双向是必须的：只往一个方向调，深色玻璃压在黑壁纸上就成了一块黑板（透射材质透过
// 黑只能得到黑），浅色玻璃压在白壁纸上又会糊成一片。把采到的明度往 u_pivot 拉，
// 暗处提、亮处压，同一块玻璃左边压得住白底、右边也透得出深色图。
vec4 shape(vec4 c, float rim) {
  float luma = dot(c.rgb, vec3(0.2126, 0.7152, 0.0722));
  // 提纯只作用在**真的有彩色**的地方。黑白灰这类中性配色带着极微弱的冷暖偏，无条件
  // 乘 u_saturation 会把它放大成肉眼可见的绿斑蓝斑（浅色底栏实测左右各一坨）。中性
  // 区域原样通过，彩色区域才提纯 —— 通透感和「花花绿绿」的分别就在这里。
  float chroma = max(max(c.r, c.g), c.b) - min(min(c.r, c.g), c.b);
  float tinted = smoothstep(0.04, 0.22, chroma);
  float boost = mix(1.0, clamp(u_saturation * (1.0 + 0.5 * rim), 0.0, 2.5), tinted);
  vec3 rgb = mix(vec3(luma), c.rgb, boost);
  float amount =
      clamp(u_lift + (u_pivot - luma) * max(u_adapt, 0.0), -0.5, 0.5) *
      (0.75 + 0.25 * rim);
  rgb = mix(rgb, vec3(step(0.0, amount)), abs(amount));
  return vec4(clamp(rgb, 0.0, 1.0), c.a);
}

// 穹顶假设法线：把面板当作一块凸透镜，越靠边界越朝外侧倾斜。
// 有了法线，高光才会随曲率走（左上打光 → 左上边缘亮、拐角处最亮），而不是横平竖直
// 的一条渐变带。
vec3 dome_normal(vec2 p, vec2 half_size, float r, float dist, float side) {
  vec2 dir = round_box_normal(p, half_size, r);
  float tilt = clamp(1.0 - dist / side, 0.0, 1.0) * 0.65;
  vec2 nxy = dir * tilt;
  return normalize(vec3(nxy, sqrt(max(1e-4, 1.0 - dot(nxy, nxy)))));
}

void main() {
  if (u_size.x <= 0.0 || u_size.y <= 0.0) {
    frag_color = vec4(0.0);
    return;
  }

  vec2 coord = FlutterFragCoord().xy;
#ifdef IMPELLER_TARGET_OPENGLES
  // Impeller 的 GLES 后端 y 轴朝上，采样前必须翻转，否则背后内容上下颠倒。
  coord.y = u_size.y - coord.y;
#endif

  vec2 half_size = u_size * 0.5;
  vec2 p = coord - half_size;
  float r = min(max(u_radius, 0.0), min(half_size.x, half_size.y));
  float band = max(u_band, 1.0);
  float side = max(min(half_size.x, half_size.y), 1.0);
  // 到边界内的距离（内部为正）。
  float dist = -sd_round_box(p, half_size, r);

  // rim：贴边量，边界 1 → 带内 0。色散与柔化只留给最外圈，保持锐利。
  float inside = clamp(dist / band, 0.0, 1.0);
  float rim = 1.0 - inside * inside * (3.0 - 2.0 * inside);
  // bend：整块面板的弯折剖面，从边界**连续**衰减到中心。iOS 的 Lensing 是「整块都
  // 是透镜」，只在一窄条里折射就会看起来像贴了一圈玻璃边。
  float bendRaw = clamp(1.0 - dist / (band * 2.2), 0.0, 1.0);
  float bend = bendRaw * bendRaw * (3.0 - 2.0 * bendRaw);

  // 整体薄透镜：采样点朝中心轻微收缩，让玻璃背后的内容略微放大。
  vec2 lens = p * (1.0 - clamp(u_magnify, 0.0, 0.25));
  vec2 base_uv = (lens + half_size) / u_size;

  vec4 color;
  if (bend <= 0.002) {
    // 不带弯折的内部：保持单次采样，玻璃成本只落在弯折区。
    color = texture(u_texture, base_uv);
  } else {
    vec2 texel = 1.0 / u_size;
    vec2 normal = round_box_normal(p, half_size, r);
    vec2 duv = -normal * (u_strength * bend) * texel;
    // 色散是沿位移方向的**几个像素**错位，与位移量无关（上限 12 设备像素兜底）。
    vec2 split = -normal * (clamp(u_chromatic, 0.0, 12.0) * rim) * texel;
    float frost = 1.0 + clamp(u_frost, 0.0, 16.0) * rim;

    vec4 refracted_r = sample_blurred(base_uv + duv + split, texel, frost);
    vec4 refracted_g = sample_blurred(base_uv + duv, texel, frost);
    vec4 refracted_b = sample_blurred(base_uv + duv - split, texel, frost);
    color = vec4(refracted_r.r, refracted_g.g, refracted_b.b, refracted_g.a);
  }

  color = shape(color, rim);

  // 固定光源下的镜面高光 + 边缘菲涅尔（屏幕混合，避免高光把颜色冲死）。
  if (u_spec > 0.0) {
    vec3 n = dome_normal(p, half_size, r, dist, side);
    vec3 light = normalize(vec3(u_light_x, u_light_y, 0.85));
    float spec = pow(max(dot(n, light), 0.0), 26.0) * u_spec;
    float fresnel = pow(1.0 - n.z, 3.0) * u_spec * 0.55;
    float lightAmount = clamp(spec + fresnel, 0.0, 1.0);
    color.rgb = clamp(color.rgb + (vec3(1.0) - color.rgb) * lightAmount, 0.0, 1.0);
  }

  frag_color = color;
}
