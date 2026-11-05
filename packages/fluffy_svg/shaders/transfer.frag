#version 460 core
// feComponentTransfer as Chrome applies it: each unpremultiplied channel
// looked up in a table of 256 entries made from its function.
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform sampler2D uInput;
// 256 by 1: the red, green and blue tables.
uniform sampler2D uColors;
// 256 by 1: the alpha table in red.
uniform sampler2D uAlpha;

out vec4 fragColor;

vec2 at(float value) {
  float index = floor(clamp(value, 0.0, 1.0) * 255.0 + 0.5);
  return vec2((index + 0.5) / 256.0, 0.5);
}

void main() {
  vec4 color = texture(uInput, FlutterFragCoord().xy / uSize);
  vec3 straight = color.rgb / max(color.a, 0.0001);
  float alpha = texture(uAlpha, at(color.a)).r;
  vec3 rgb = vec3(texture(uColors, at(straight.r)).r,
                  texture(uColors, at(straight.g)).g,
                  texture(uColors, at(straight.b)).b);
  fragColor = vec4(rgb * alpha, alpha);
}
