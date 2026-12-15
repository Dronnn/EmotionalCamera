//
//  Shaders.metal
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

#include <metal_stdlib>
using namespace metal;

struct Particle {
    float2 center;
    float2 size;
    float rotation;
    float opacity;
    float outset;
    float light;
    uint slice;
};

struct FrameVertex {
    float4 position [[position]];
    float2 uv;
};

struct SpriteVertex {
    float4 position [[position]];
    float2 uv;
    float opacity [[flat]];
    float light [[flat]];
    uint slice [[flat]];
};

constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);

vertex FrameVertex frameVertex(uint id [[vertex_id]]) {
    float2 uv = float2(id & 1, id >> 1);
    return { float4(uv.x * 2 - 1, 1 - uv.y * 2, 0, 1), uv };
}

fragment float4 frameFragment(FrameVertex in [[stage_in]], texture2d<float> frame [[texture(0)]]) {
    return float4(frame.sample(smooth, in.uv).rgb, 1);
}

// The camera again, only where the subject is.
fragment float4 subjectFragment(FrameVertex in [[stage_in]],
                                texture2d<float> frame [[texture(0)]],
                                texture2d<float> mask [[texture(1)]]) {
    float alpha = smoothstep(0.3, 0.7, mask.sample(smooth, in.uv).r);
    return float4(frame.sample(smooth, in.uv).rgb, 1) * alpha;
}

vertex SpriteVertex spriteVertex(uint id [[vertex_id]], uint instance [[instance_id]],
                                 constant Particle *particles [[buffer(0)]],
                                 constant float &height [[buffer(1)]]) {
    Particle particle = particles[instance];
    float2 uv = float2(id & 1, id >> 1);
    float2 corner = (uv - 0.5) * particle.size * particle.outset;
    float s = sin(particle.rotation), c = cos(particle.rotation);
    float2 point = particle.center + float2(corner.x * c - corner.y * s, corner.x * s + corner.y * c);

    SpriteVertex out;
    out.position = float4(point.x * 2 - 1, 1 - point.y / height * 2, 0, 1);
    out.uv = uv;
    out.opacity = particle.opacity;
    out.light = particle.light;
    out.slice = particle.slice;
    return out;
}

// Sprites are premultiplied. Zero alpha turns normal blending into added light.
fragment float4 spriteFragment(SpriteVertex in [[stage_in]], texture2d_array<float> sprites [[texture(0)]]) {
    float4 color = sprites.sample(smooth, in.uv, in.slice) * in.opacity;
    color.a *= 1 - in.light;
    return color;
}

// A small, wide and soft copy of the subject mask. It reaches beyond the outline, so nothing that fades with it
// shows the outline or the delay of the mask.
fragment float4 softMaskFragment(FrameVertex in [[stage_in]], texture2d<float> mask [[texture(0)]]) {
    float sum = 0, total = 0;
    for (int y = -7; y <= 7; y++) {
        for (int x = -7; x <= 7; x++) {
            float weight = exp(-float(x * x + y * y) / 24);
            sum += weight * mask.sample(smooth, in.uv + float2(x, y) * float2(1.0 / 68, 1.0 / 120)).r;
            total += weight;
        }
    }
    return smoothstep(0.02, 0.45, sum / total);
}

fragment float4 veilFragment(SpriteVertex in [[stage_in]],
                             texture2d_array<float> sprites [[texture(0)]],
                             texture2d<float> softMask [[texture(1)]],
                             constant float2 &target [[buffer(0)]]) {
    float4 color = sprites.sample(smooth, in.uv, in.slice) * in.opacity;
    return color * (1 - softMask.sample(smooth, in.position.xy / target).r);
}

// The second camera in a rounded window. The picture fills the window and is cropped to its shape.
fragment float4 windowFragment(SpriteVertex in [[stage_in]], texture2d<float> picture [[texture(0)]], constant float2 &size [[buffer(0)]]) {
    float pictureAspect = float(picture.get_height()) / float(picture.get_width());
    float windowAspect = size.y / size.x;
    float2 crop = pictureAspect > windowAspect ? float2(1, windowAspect / pictureAspect) : float2(pictureAspect / windowAspect, 1);
    float3 color = picture.sample(smooth, (in.uv - 0.5) * crop + 0.5).rgb;

    float radius = 0.12 * min(size.x, size.y);
    float2 corner = abs((in.uv - 0.5) * size) - size / 2 + radius;
    float edge = length(max(corner, 0.0)) + min(max(corner.x, corner.y), 0.0) - radius;
    float pixel = fwidth(edge);
    float border = smoothstep(-0.007 - pixel, -0.007, edge);
    return float4(mix(color, float3(1, 0.957, 0.894), border), 1) * (1 - smoothstep(-pixel, 0.0, edge));
}

fragment float4 overlayFragment(SpriteVertex in [[stage_in]], texture2d<float> image [[texture(0)]]) {
    return image.sample(smooth, in.uv) * in.opacity;
}
