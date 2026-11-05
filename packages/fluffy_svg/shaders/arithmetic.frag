#version 460 core
// feComposite's arithmetic operator as Skia draws it for Chrome:
// k1 * i1 * i2 + k2 * i1 + k3 * i2 + k4 on premultiplied colors, each
// channel clamped to 0..1 and the colors to the alpha.
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec4 uK;
uniform sampler2D uFirst;
uniform sampler2D uSecond;

out vec4 fragColor;

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 first = texture(uFirst, uv);
  vec4 second = texture(uSecond, uv);
  vec4 result = uK.x * first * second + uK.y * first + uK.z * second + uK.w;
  result = clamp(result, 0.0, 1.0);
  result.rgb = min(result.rgb, vec3(result.a));
  fragColor = result;
}
