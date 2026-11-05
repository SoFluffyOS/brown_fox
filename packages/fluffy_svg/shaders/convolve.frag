#version 460 core
// feConvolveMatrix as Skia draws it for Chrome: the kernel given in the
// order it is applied, its taps read past the input's edges by edgeMode.
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec2 uOrder;
uniform vec2 uTarget;
uniform float uGain;
uniform float uBias;
uniform float uConvolveAlpha;
// 0 duplicate (clamp), 1 wrap, 2 none (transparent).
uniform float uEdgeMode;
uniform float uKernel[100];
uniform sampler2D uInput;

out vec4 fragColor;

vec4 at(vec2 coord) {
  vec2 pixel = floor(coord);
  if (uEdgeMode < 0.5) {
    pixel = clamp(pixel, vec2(0.0), uSize - 1.0);
  } else if (uEdgeMode < 1.5) {
    pixel = mod(pixel, uSize);
  } else if (pixel.x < 0.0 || pixel.y < 0.0 || pixel.x >= uSize.x || pixel.y >= uSize.y) {
    return vec4(0.0);
  }
  return texture(uInput, (pixel + 0.5) / uSize);
}

void main() {
  vec2 coord = FlutterFragCoord().xy;
  vec4 sum = vec4(0.0);
  float origAlpha = 0.0;
  for (int i = 0; i < 100; i++) {
    float index = float(i);
    if (index >= uOrder.x * uOrder.y) break;
    vec2 kernelPos = vec2(mod(index, uOrder.x), floor(index / uOrder.x));
    vec4 c = at(coord + kernelPos - uTarget);
    if (uConvolveAlpha < 0.5) {
      if (kernelPos == uTarget) origAlpha = c.a;
      c = vec4(c.rgb / max(c.a, 0.0001), c.a);
    }
    sum += c * uKernel[i];
  }
  vec4 color = sum * uGain + uBias;
  if (uConvolveAlpha < 0.5) {
    color = vec4(color.rgb * origAlpha, origAlpha);
  } else {
    color.a = clamp(color.a, 0.0, 1.0);
  }
  color.rgb = clamp(color.rgb, 0.0, color.a);
  fragColor = color;
}
