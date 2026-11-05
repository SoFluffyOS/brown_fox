#version 460 core
// feTurbulence as Skia draws it for Chrome (sk_perlin_noise_shader): the
// lattice and gradients come from tables made from the seed on the CPU.
#include <flutter/runtime_effect.glsl>

// User units of the filter space at its pixel (0, 0), and per pixel.
uniform vec2 uOrigin;
uniform vec2 uPixel;
uniform vec2 uFrequency;
uniform vec2 uStitch;
uniform float uOctaves;
uniform float uFractal;
uniform float uStitching;
// 256 by 1: the lattice selector in red.
uniform sampler2D uLattice;
// 256 by 4, a row a channel: the gradient's x as 16 bits in red (low) and
// green (high), its y's low byte in blue.
uniform sampler2D uNoiseA;
// The gradient's y high byte in red.
uniform sampler2D uNoiseB;

out vec4 fragColor;

float lattice(float index) {
  return floor(texture(uLattice, vec2((mod(index, 256.0) + 0.5) / 256.0, 0.5)).r * 255.0 + 0.5);
}

vec2 gradient(float index, float channel) {
  vec2 at = vec2((mod(index, 256.0) + 0.5) / 256.0, (channel + 0.5) / 4.0);
  vec4 a = texture(uNoiseA, at);
  vec4 b = texture(uNoiseB, at);
  float x = a.g + a.r / 256.0;
  float y = b.r + a.b / 256.0;
  return vec2(x, y) * 2.0 - 1.0;
}

vec4 noise(vec2 noiseVec, vec2 stitch) {
  vec4 floorVal;
  floorVal.xy = floor(noiseVec);
  floorVal.zw = floorVal.xy + vec2(1.0);
  if (uStitching > 0.5) {
    floorVal -= step(stitch.xyxy, floorVal) * stitch.xyxy;
  }
  // The lattice index scaled by 256/255 and floored, as Skia samples its
  // noise texture: 255 lands on the next row of 256.
  float latticeX = lattice(floorVal.x);
  float latticeY = lattice(floorVal.z);
  vec4 indices = vec4(
    floor(latticeX * 256.0 / 255.0) + floorVal.y,
    floor(latticeY * 256.0 / 255.0) + floorVal.y,
    floor(latticeX * 256.0 / 255.0) + floorVal.w,
    floor(latticeY * 256.0 / 255.0) + floorVal.w);
  vec2 fractVal = fract(noiseVec);
  vec2 smoothed = smoothstep(0.0, 1.0, fractVal);
  vec4 result;
  for (int channel = 0; channel < 4; channel++) {
    float c = float(channel);
    vec2 f = fractVal;
    float u = dot(gradient(indices.x, c), f);
    f.x -= 1.0;
    float v = dot(gradient(indices.y, c), f);
    float a = mix(u, v, smoothed.x);
    f.y -= 1.0;
    v = dot(gradient(indices.w, c), f);
    f.x += 1.0;
    u = dot(gradient(indices.z, c), f);
    float b = mix(u, v, smoothed.x);
    result[channel] = mix(a, b, smoothed.y);
  }
  return result;
}

void main() {
  vec2 coords = uOrigin + FlutterFragCoord().xy * uPixel;
  vec2 noiseVec = (coords + 0.5) * uFrequency;
  vec4 color = vec4(0.0);
  vec2 stitch = uStitch;
  float ratio = 1.0;
  for (int octave = 0; octave < 32; octave++) {
    if (float(octave) >= uOctaves) break;
    vec4 value = noise(noiseVec, stitch);
    if (uFractal < 0.5) value = abs(value);
    color += value * ratio;
    noiseVec *= 2.0;
    ratio *= 0.5;
    stitch *= 2.0;
  }
  if (uFractal > 0.5) color = color * 0.5 + 0.5;
  color = clamp(color, 0.0, 1.0);
  fragColor = vec4(color.rgb * color.a, color.a);
}
