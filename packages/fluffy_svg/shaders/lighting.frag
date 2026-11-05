#version 460 core
// feDiffuseLighting and feSpecularLighting as Skia draws them for Chrome
// (sk_normal and sk_lighting): a Sobel normal of the input's alpha, edges
// repeated, lit by a distant, point or spot light.
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
// The pixels the input covers, inset by half a pixel.
uniform vec4 uEdges;
// The surface scale, in pixels.
uniform float uDepth;
uniform float uShininess;
// 0 diffuse, 1 specular.
uniform float uMaterial;
// -1 distant, 0 point, 1 spot.
uniform float uLightType;
uniform vec3 uLightPos;
uniform float uFalloff;
// The direction to a distant light, or a spot light's direction.
uniform vec3 uLightDir;
uniform float uCosCutoff;
// The light's color times the lighting constant, each channel in 0..1.
uniform vec3 uColor;
uniform sampler2D uInput;

out vec4 fragColor;

float alphaAt(vec2 coord) {
  vec2 at = clamp(coord, uEdges.xy, uEdges.zw);
  return texture(uInput, at / uSize).a;
}

void main() {
  vec2 coord = FlutterFragCoord().xy;
  vec3 c0 = vec3(alphaAt(coord + vec2(-1, -1)), alphaAt(coord + vec2(-1, 0)),
                 alphaAt(coord + vec2(-1, 1)));
  vec3 c1 = vec3(alphaAt(coord + vec2(0, -1)), alphaAt(coord),
                 alphaAt(coord + vec2(0, 1)));
  vec3 c2 = vec3(alphaAt(coord + vec2(1, -1)), alphaAt(coord + vec2(1, 0)),
                 alphaAt(coord + vec2(1, 1)));
  vec3 sobel = 0.25 * vec3(1.0, 2.0, 1.0);
  vec3 r0 = vec3(c0.x, c1.x, c2.x);
  vec3 r2 = vec3(c0.z, c1.z, c2.z);
  float nx = dot(sobel, c2) - dot(sobel, c0);
  float ny = dot(sobel, r2) - dot(sobel, r0);
  vec3 normal = normalize(vec3(-uDepth * vec2(nx, ny), 1.0));
  vec3 surface = vec3(coord, uDepth * c1.y);
  vec3 toLight = uLightDir;
  if (uLightType >= 0.0) toLight = normalize(uLightPos - surface);
  vec3 color = uColor;
  if (uLightType > 0.0) {
    float threshold = 0.016;
    float cosAngle = -dot(toLight, uLightDir);
    float scale = 0.0;
    if (cosAngle >= uCosCutoff) {
      scale = pow(cosAngle, uFalloff);
      if (cosAngle < uCosCutoff + threshold) {
        scale = scale * (cosAngle - uCosCutoff) / threshold;
      }
    }
    color *= scale;
  }
  if (uMaterial < 0.5) {
    color = clamp(dot(normal, toLight) * color, 0.0, 1.0);
    fragColor = vec4(color, 1.0);
    return;
  }
  vec3 halfDir = normalize(toLight + vec3(0.0, 0.0, 1.0));
  color = clamp(pow(dot(normal, halfDir), uShininess) * color, 0.0, 1.0);
  fragColor = vec4(color, max(max(color.r, color.g), color.b));
}
