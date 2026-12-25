extension GlassLens {
    /// `outside` is the distance to the edge of the glass, below 0 inside of it. The corner is rounder than a circle's, as
    /// Apple's are, except where the end of the glass is a half circle.
    static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Values { float4 frame; float4 scene; float4 glass; float4 unit; };

    static float outside(float2 at, float2 half_, float corner) {
        float low = min(half_.x, half_.y);
        float reach = min(corner * 1.25, low);
        float power = 2 + 0.5 * saturate((low - corner) / max(corner * 0.25, 1.0));
        float2 to = abs(at) - half_ + reach;
        float2 far = max(to, 0.0);
        float round_ = pow(pow(far.x, power) + pow(far.y, power), 1 / power);
        return min(max(to.x, to.y), 0.0) + round_ - reach;
    }

    static float3 see(texture2d<float> picture, float2 pixel, constant Values &v, float frost) {
        constexpr sampler smooth(filter::linear, mip_filter::linear, address::mirrored_repeat);
        float2 at = (pixel / v.scene.xy - 0.5) * v.scene.zw + 0.5;
        // Pixels of the picture for each one here.
        float ratio = picture.get_width() * v.scene.z / v.scene.x;
        float level = max(0.0, log2(max(frost * ratio, 1.0)));
        float2 step_ = frost * v.scene.zw / v.scene.xy;
        float3 sum = picture.sample(smooth, at, level).rgb * 2;
        for (int turn = 0; turn < 6; turn++) {
            float angle = turn * M_PI_F / 3;
            sum += picture.sample(smooth, at + float2(cos(angle), sin(angle)) * step_, level).rgb;
        }
        return sum / 8;
    }

    kernel void lens(texture2d<float> picture [[texture(0)]], texture2d<float, access::write> target [[texture(1)]],
                     constant Values &v [[buffer(0)]], uint2 id [[thread_position_in_grid]]) {
        if (id.x >= target.get_width() || id.y >= target.get_height()) return;
        float2 half_ = v.frame.zw / 2, at = float2(id) + 0.5 - half_;
        float corner = v.glass.x, edge = v.glass.y, thickness = v.glass.z, unit = v.unit.x;
        float gap = outside(at, half_, corner);
        float cover = saturate(0.5 - gap);
        if (cover <= 0) { target.write(float4(0), id); return; }
        float2 lean = float2(outside(at + float2(1, 0), half_, corner) - outside(at - float2(1, 0), half_, corner),
                             outside(at + float2(0, 1), half_, corner) - outside(at - float2(0, 1), half_, corner));
        float2 out_ = length(lean) > 1e-4 ? normalize(lean) : float2(0);

        // The edge is as steep as a squircle: upright at its end, flat where the middle begins.
        float along = saturate(-gap / edge), rest = 1 - along;
        float height = pow(max(1 - pow(rest, 4.0), 1e-4), 0.25);
        float slope = pow(rest, 3.0) / pow(height, 3.0) * thickness / edge;
        float into = atan(slope);
        // How far a straight look down lands to the side, for red, green and blue.
        float3 index = float3(1.38, 1.5, 1.66), push;
        for (int c = 0; c < 3; c++) push[c] = height * thickness * tan(into - asin(sin(into) / index[c]));
        float frost = unit * mix(1.6, 0.5, smoothstep(0.0, 0.7, rest));
        float2 here = v.frame.xy + half_ + at;
        float3 colour = float3(see(picture, here - out_ * push.r, v, frost).r,
                               see(picture, here - out_ * push.g, v, frost).g,
                               see(picture, here - out_ * push.b, v, frost).b);
        colour *= 1 - v.glass.w;

        float grey = dot(colour, float3(0.299, 0.587, 0.114));
        colour = saturate(mix(float3(grey), colour, 1.18));
        colour = mix(colour, float3(1), 0.12);
        // Light from the top left leaves the glass again at the bottom right.
        float side = dot(out_, normalize(float2(-0.55, -0.83)));
        float shine = pow(abs(side), 2.5) * (side > 0 ? 1.0 : 0.75);
        float line = 1 - smoothstep(0.6 * unit, 1.5 * unit, -gap);
        colour += line * (0.10 + 0.6 * shine);
        colour += pow(rest, 3.0) * 0.2 * shine;
        // The sides that the light does not reach are a little darker.
        colour *= 1 - pow(rest, 2.0) * 0.08 * (1 - shine);
        target.write(float4(saturate(colour) * cover, cover), id);
    }
    """
}
