//
//  Fireworks.metal
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

#include <metal_stdlib>
using namespace metal;

// Every spark is computed from its number and the age of the shell: nothing is stored between frames.
// The layout matches `ShellUniforms`.
struct Shell {
    float2 center;
    float age;          // seconds since the burst, negative while the shell rises
    float rise;
    float scale;
    float height;
    uint seed;
    uint part;
    uint shape;
    uint stars;
    uint segments;
    uint flags;
    float speed;
    float spread;
    float drag;
    float gravity;
    float life;
    float trail;
    float width;
    float split;
    packed_float3 from;
    packed_float3 to;
};

constant uint partRise = 1, partFlash = 2, partTrunk = 3;
constant uint shapePalm = 1, shapeFan = 2, shapeRing = 3, shapeHeart = 4;
constant uint glitters = 1, blinks = 2, crackles = 4;

struct Spark {
    float4 position [[position]];
    float2 scene;
    float3 color;
    float opacity;
    // Distance along the line beyond its head, and across it, in half widths.
    float2 local;
    float tail [[flat]];
    bool isFlash [[flat]];
};

// `pow` of zero is undefined with fast math.
static float power(float x, float exponent) {
    return x <= 1e-5 ? 0 : pow(x, exponent);
}

static float hash(uint a, uint b) {
    uint x = a * 0x9E3779B1u ^ b * 0x85EBCA77u;
    x ^= x >> 15; x *= 0x2C1B3C6Du; x ^= x >> 12; x *= 0x297A2D39u; x ^= x >> 15;
    return float(x) * (1.0 / 4294967296.0);
}

// Linear drag and gravity in closed form.
static float2 place(float2 start, float2 velocity, float drag, float gravity, float t) {
    float e = (1 - exp(-drag * t)) / drag;
    return start + velocity * e + float2(0, gravity / drag * (t - e));
}

static float2 speedAt(float2 velocity, float drag, float gravity, float t) {
    float e = exp(-drag * t);
    return velocity * e + float2(0, gravity / drag * (1 - e));
}

static float fade(float t, float life) {
    float x = t / life;
    return x < 0.55 ? 1 : max(0.0, 1 - power((x - 0.55) / 0.45, 1.4));
}

static float2 direction(constant Shell &shell, uint star) {
    float share = float(star) / float(shell.stars);
    if (shell.shape == shapeHeart) {
        float a = share * 2 * M_PI_F, s = sin(a);
        return float2(16 * s * s * s, -(13 * cos(a) - 5 * cos(2 * a) - 2 * cos(3 * a) - cos(4 * a))) / 17;
    }
    if (shell.shape == shapeRing) {
        float turn = hash(shell.seed, 1) * 2 * M_PI_F, a = share * 2 * M_PI_F;
        float2 p = float2(cos(a), sin(a) * (0.35 + 0.4 * hash(shell.seed, 2)));
        return float2(p.x * cos(turn) - p.y * sin(turn), p.x * sin(turn) + p.y * cos(turn));
    }
    if (shell.shape == shapeFan) {
        float a = -M_PI_F * (0.12 + 0.76 * (float(star) + 0.5 * hash(shell.seed, star * 8 + 11)) / float(shell.stars));
        return float2(cos(a), sin(a));
    }
    // Evenly over a sphere, seen from the side.
    float z = 1 - 2 * (float(star) + 0.5) / float(shell.stars);
    float a = float(star) * 2.399963 + hash(shell.seed, star * 8 + 11) * 0.5;
    float2 p = float2(sqrt(1 - z * z) * cos(a), z);
    return shell.shape == shapePalm ? float2(p.x, p.y * 0.75 - 0.18) : p;
}

vertex Spark sparkVertex(uint id [[vertex_id]], uint instance [[instance_id]], constant Shell &shell [[buffer(0)]]) {
    float2 a = shell.center, b = a;
    float width = shell.width * shell.scale, opacityA = 0, opacityB = 0;
    float3 from = float3(shell.from), to = float3(shell.to), color = from;
    bool isHead = false, isFlash = false;
    uint frame = uint(max(0.0, shell.age + 10) * 24);
    float gravity = shell.gravity * shell.scale;

    if (shell.part == partRise) {
        float t = shell.age + shell.rise, step = 0.022;
        float back = t - float(instance) * step, ground = shell.height * 1.02;
        float lean = 0.05 * (hash(shell.seed, 3) - 0.5);
        float xa = clamp(back / shell.rise, 0.0, 1.0), xb = clamp((back - step) / shell.rise, 0.0, 1.0);
        a = float2(shell.center.x + (1 - xa) * lean, mix(ground, shell.center.y, 1 - power(1 - xa, 2.1)));
        b = float2(shell.center.x + (1 - xb) * lean, mix(ground, shell.center.y, 1 - power(1 - xb, 2.1)));
        width = (shell.shape == shapePalm ? 0.010 : 0.005) * shell.scale * (1 - float(instance) / 20);
        float flicker = 0.6 + 0.4 * hash(shell.seed + frame, instance);
        opacityA = back > 0 ? (1 - float(instance) / 18) * flicker : 0;
        opacityB = back > 0 ? (1 - float(instance + 1) / 18) * flicker : 0;
        color = float3(1, 0.72, 0.32);
        isHead = instance == 0;
    } else if (shell.part == partFlash) {
        width = 0.62 * shell.scale;
        opacityA = opacityB = 0.85 * power(max(0.0, 1 - shell.age / 0.22), 1.5);
        color = from * 0.5 + float3(0.5, 0.47, 0.4);
        isHead = isFlash = true;
    } else if (shell.part == partTrunk) {
        float u = float(instance) / 26;
        a += float2(0, u * 0.42 * shell.scale);
        b = a + float2(0, 0.42 / 26 * shell.scale);
        width = 0.009 * shell.scale * (1 - 0.4 * u);
        opacityA = opacityB = max(0.0, 1 - shell.age / 1.4) * (1 - u) * (0.4 + 0.6 * hash(shell.seed + frame, instance));
        color = to;
    } else {
        uint children = shell.split > 0 ? 4 : 1;
        uint segment = instance % shell.segments, child = instance / shell.segments % children, star = instance / shell.segments / children;
        float2 start = shell.center;
        float2 velocity = direction(shell, star) * shell.speed * shell.scale * (1 - shell.spread * hash(shell.seed, star * 8 + 12));
        float life = shell.life * (0.82 + 0.18 * hash(shell.seed, star * 8 + 13)), phase = hash(shell.seed, star * 8 + 14);
        float t = shell.age, trail = shell.trail;
        bool isOn = true;

        if (shell.split > 0) {
            if (t > shell.split) {
                float2 now = speedAt(velocity, shell.drag, gravity, shell.split);
                start = place(start, velocity, shell.drag, gravity, shell.split);
                float angle = atan2(now.y, now.x) + M_PI_F / 4 + float(child) * M_PI_F / 2;
                velocity = now * 0.4 + float2(cos(angle), sin(angle)) * 0.3 * shell.scale;
                t -= shell.split;
                life = 1.15;
            } else {
                isOn = child == 0;
            }
        }
        if (shell.flags & blinks) {
            isOn = fract(t * 5.5 + phase) < 0.22 || t < 0.25;
        }
        float when = 0.75 + phase * 1.1;
        if ((shell.flags & crackles) && t > when) {
            // The star is gone, six short sparks fly from its place.
            float2 place0 = place(start, velocity, shell.drag, gravity, when);
            float dt = t - when, angle = phase * 40 + float(segment) * 1.047;
            float2 ray = float2(cos(angle), sin(angle)) * 0.055 * shell.scale;
            a = place0 + ray * (1 - exp(-12 * dt));
            b = place0 + ray * (1 - exp(-12 * max(0.0, dt - 0.04)));
            opacityA = dt < 0.22 ? 1 - dt / 0.22 : 0;
            opacityB = opacityA * 0.3;
            color = float3(1, 0.93, 0.75);
            isHead = true;
        } else if (isOn && t >= 0 && t < life) {
            float u = float(segment) / float(shell.segments), v = float(segment + 1) / float(shell.segments);
            float ta = max(0.0, t - trail * u), tb = max(0.0, t - trail * v);
            a = place(start, velocity, shell.drag, gravity, ta);
            b = place(start, velocity, shell.drag, gravity, tb);
            float light = fade(t, life);
            float lightA = light, lightB = light;
            if (shell.flags & glitters) {
                // Neighbouring pieces meet at the same brightness.
                lightA *= 0.5 + 0.7 * hash(shell.seed + frame, star * 64 + segment);
                lightB *= 0.5 + 0.7 * hash(shell.seed + frame, star * 64 + segment + 1);
            }
            opacityA = ta > 0 || segment == 0 ? lightA * power(1 - u, 1.5) : 0;
            opacityB = trail == 0 ? opacityA : lightB * power(1 - v, 1.5);
            width *= 1 - 0.65 * u;
            float hot = segment == 0 ? max(0.0, 1 - t / 0.25) * 0.8 : 0;
            color = mix(mix(from, to, min(1.0, t / life * 1.3)), float3(1, 1, 0.95), hot);
            isHead = segment == 0;
        }
    }

    bool atTail = id & 1;
    float side = (id >> 1) ? 1 : -1;
    float2 along = a - b;
    float len = length(along);
    bool isPoint = len < 1e-5;
    along = isPoint ? float2(0, -1) : along / len;
    float half_ = width / 2, reach = half_ * (isFlash ? 1 : 6);
    float head = isHead ? reach : 0, tail = isPoint ? reach : 0;
    float2 point = (atTail ? b - along * tail : a + along * head) + float2(-along.y, along.x) * side * reach;

    Spark out;
    out.position = opacityA + opacityB <= 0 ? float4(2, 2, 0, 1) : float4(point.x * 2 - 1, 1 - point.y / shell.height * 2, 0, 1);
    out.scene = float2(point.x, point.y / shell.height);
    out.color = color;
    out.opacity = atTail ? opacityB : opacityA;
    out.local = float2(atTail ? -(len + tail) : head, side * reach) / half_;
    out.tail = len / half_;
    out.isFlash = isFlash;
    return out;
}

constexpr sampler soft(filter::linear, address::clamp_to_edge);

// Added light with zero alpha. It fades out smoothly towards the subject: there is no outline to see.
fragment float4 sparkFragment(Spark in [[stage_in]], texture2d<float> softMask [[texture(1)]], constant float &behind [[buffer(0)]]) {
    float beyond = in.local.x > 0 ? in.local.x : max(0.0, -in.local.x - in.tail);
    float d = length(float2(beyond, in.local.y));
    float light = in.isFlash
        ? power(max(0.0, 1 - d), 2.5)
        : 1 - smoothstep(0.6, 1.4, d) + 0.32 * exp(-d * d / 3) + 0.1 * exp(-d * d / 10) * (1 - smoothstep(4.5, 6.0, d));
    float3 color = in.isFlash ? mix(in.color, float3(1), light) : in.color;
    float subject = behind * softMask.sample(soft, in.scene).r;
    return float4(color * light * in.opacity * (1 - smoothstep(0.08, 0.75, subject)), 0);
}
