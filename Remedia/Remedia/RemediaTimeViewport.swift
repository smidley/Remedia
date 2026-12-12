// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import MediaAccessibility
import MetalKit
import UIKit

/// The hull, glass and controls stay put. Only the scene beyond the pane refracts.
final class RemediaTimeViewport: UIView, MTKViewDelegate {
    private let rim = CAShapeLayer()
    private let aperture = UIView()
    private let maskShape = CAShapeLayer()
    private(set) lazy var reflection = RemediaTimeReflection(on: aperture.layer)
    private let sky = UIImageView(image: RemediaTimeSky(decade: 1990).still)
    private let fallbackTrails = CAShapeLayer()
    private(set) var destination: RemediaTimeSky?
    private var origin = RemediaTimeSky(decade: 1990)
    private var flightBegan = -Double.infinity
    private var direction: Float = 1
    private var trailBrightness: Float = 1
    private let metal = MTKView()
    private var resources: Optics?
    private static var preparation: Task<Optics?, Never>?
    private var began = -Double.infinity
    private var from: Float = 0
    private var target: Float = 0
    private var settling: Task<Void, Never>?
    private var pending: Int?
    /// Told, with the decade, each time the sky has begun to change to another one: the cabin's metal catches
    /// the new sky's light a beat later.
    var onArrival: ((Int) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        rim.fillColor = UIColor(white: 0.047, alpha: 1).cgColor
        rim.strokeColor = UIColor(white: 0.38, alpha: 1).cgColor
        rim.lineWidth = 2
        layer.addSublayer(rim)
        addSubview(aperture)
        aperture.layer.mask = maskShape
        sky.contentMode = .scaleAspectFill
        sky.clipsToBounds = true
        aperture.addSubview(sky)
        metal.isPaused = true
        metal.isHidden = true
        metal.preferredFramesPerSecond = 60
        metal.autoResizeDrawable = false
        metal.colorPixelFormat = .bgra8Unorm
        metal.delegate = self
        aperture.addSubview(metal)
        fallbackTrails.strokeColor = UIColor(red: 0.66, green: 0.83, blue: 1, alpha: 0.8).cgColor
        fallbackTrails.lineWidth = 1.5
        fallbackTrails.opacity = 0
        aperture.layer.addSublayer(fallbackTrails)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not Storyboard-backed") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { stop(); return }
        guard resources == nil, let image = RemediaTimeSky.atlas else { return }
        if Self.preparation == nil { Self.preparation = Task { await Optics.prepare(image) } }
        Task { [weak self] in
            let ready = await Self.preparation?.value
            guard let self else { return }
            resources = ready
            metal.device = ready?.queue.device
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        rim.frame = bounds
        rim.path = outline(bounds.insetBy(dx: 1, dy: 1))
        aperture.frame = bounds.insetBy(dx: 8, dy: 8)
        let b = aperture.bounds
        maskShape.frame = b
        maskShape.path = outline(b)
        sky.frame = b
        metal.frame = b
        // Cap the offscreen workload even when the TV is driving a 4K drawable.
        let scale = min(traitCollection.displayScale, 1280 / max(b.width, 1))
        metal.drawableSize = CGSize(width: max(1, (b.width * scale).rounded()), height: max(1, (b.height * scale).rounded()))
        reflection.layout(in: b)
    }

    private func outline(_ b: CGRect) -> CGPath {
        let cut = b.height * 0.16
        let path = UIBezierPath()
        path.move(to: CGPoint(x: b.minX + cut, y: b.minY))
        for p in [CGPoint(x: b.maxX - cut, y: b.minY), CGPoint(x: b.maxX, y: b.minY + cut),
                  CGPoint(x: b.maxX - cut * 0.6, y: b.maxY - cut), CGPoint(x: b.maxX - cut * 1.8, y: b.maxY),
                  CGPoint(x: b.minX + cut * 1.8, y: b.maxY), CGPoint(x: b.minX + cut * 0.6, y: b.maxY - cut),
                  CGPoint(x: b.minX, y: b.minY + cut)] { path.addLine(to: p) }
        path.close()
        return path.cgPath
    }

    func stop() {
        metal.isPaused = true
        metal.isHidden = true
        flightBegan = -.infinity
        fallbackTrails.removeAllAnimations()
        began = -.infinity
        target = 0
        sky.layer.removeAllAnimations()
        sky.transform = .identity
    }

    /// The dial is on `decade`. The first sky, a still one with Reduce Motion and one in no window follow at once;
    /// otherwise the sky changes only once the dial has rested there for `RemediaMotion.timeMachineSkySettle`,
    /// so turning through several decades shows only the last one's sky. A dial that comes back to the decade
    /// on show lets the change that waited go.
    func settle(on decade: Int) {
        settling?.cancel()
        settling = nil
        pending = nil
        guard let shown = destination?.decade else { return travel(to: decade) }
        guard shown != decade else { return }
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return travel(to: decade) }
        pending = decade
        settling = Task { [weak self] in
            try? await Task.sleep(for: .seconds(RemediaMotion.timeMachineSkySettle))
            guard !Task.isCancelled, let self else { return }
            settling = nil
            pending = nil
            let former = destination?.decade
            travel(to: decade)
            if let former, former != decade { onArrival?(decade) }
        }
    }

    /// The screen stops (a film's page opens over it, the app goes inactive): a change that waited for the dial
    /// to rest is made now with no flight and no light, so nothing is let off behind the page and the sky
    /// still agrees with the dial.
    func settleAtOnce() {
        settling?.cancel()
        settling = nil
        guard let decade = pending else { return }
        pending = nil
        let next = RemediaTimeSky(decade: decade)
        destination = next
        origin = next
        sky.image = next.still
    }

    func travel(to decade: Int) {
        let next = RemediaTimeSky(decade: decade)
        guard next != destination else { return }
        let previous = destination
        let now = CACurrentMediaTime()
        if now - flightBegan >= RemediaMotion.timeMachineFlight * 0.5 { origin = previous ?? next }
        destination = next
        sky.image = next.still
        guard let previous, window != nil, !UIAccessibility.isReduceMotionEnabled else { stop(); return }
        direction = decade > previous.decade ? 1 : -1
        trailBrightness = MADimFlashingLightsEnabled() ? 0.32 : 1
        flightBegan = now
        began = -.infinity
        if resources != nil {
            metal.isHidden = false
            metal.isPaused = false
        } else {
            let b = aperture.bounds
            let path = UIBezierPath()
            for i in 0..<120 {
                let angle = CGFloat(i) * 2.39996
                let length = b.width * (0.16 + CGFloat((i * 19) % 67) / 100)
                let center = CGPoint(x: b.midX, y: b.midY)
                path.move(to: CGPoint(x: center.x + cos(angle) * length * 0.16, y: center.y + sin(angle) * length * 0.16))
                path.addLine(to: CGPoint(x: center.x + cos(angle) * length, y: center.y + sin(angle) * length))
            }
            fallbackTrails.path = path.cgPath
            let flash = CAKeyframeAnimation(keyPath: "opacity")
            flash.values = [0, trailBrightness * 0.62, 0]
            flash.duration = RemediaMotion.timeMachineFlight
            fallbackTrails.add(flash, forKey: "jump")
            sky.transform = CGAffineTransform(scaleX: 1.36, y: 1.36)
            RemediaMotion.animate(RemediaMotion.timeMachineFlight) { self.sky.transform = .identity }
        }
    }

    func bend(by impulse: Double) {
        guard impulse.isFinite, impulse != 0, window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        let now = CACurrentMediaTime()
        guard now - flightBegan >= RemediaMotion.timeMachineFlight else { return }
        from = strength(at: now)
        target = max(-1, min(1, from + Float(impulse)))
        began = now
        if resources != nil {
            metal.isHidden = false
            metal.isPaused = false
        } else {
            // The still also responds while the GPU pipeline warms up, or on a device without Metal.
            let bank = CGAffineTransform(translationX: CGFloat(target) * bounds.width * 0.035, y: 0)
            sky.transform = bank.scaledBy(x: 1.12, y: 1.12)
            RemediaMotion.animate(RemediaMotion.timeMachineWarp) { self.sky.transform = .identity }
        }
    }

    private func strength(at now: Double) -> Float {
        let t = Float((now - began) / RemediaMotion.timeMachineWarp)
        guard t < 1 else { return 0 }
        let rise = min(1, max(0, t / 0.13))
        let decay = max(0, (t - 0.13) / 0.87)
        return (from + (target - from) * rise) * (1 - decay * decay * (3 - 2 * decay))
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let progress = (now - flightBegan) / RemediaMotion.timeMachineFlight
        let jumping = progress < 1
        guard window != nil, !UIAccessibility.isReduceMotionEnabled, jumping || now - began < RemediaMotion.timeMachineWarp else { stop(); return }
        guard let resources, let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let cmd = resources.queue.makeCommandBuffer(), let encoder = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        let aspect = Float(drawable.texture.width) / Float(drawable.texture.height)
        let scene = destination ?? RemediaTimeSky(decade: 1990)
        var motion = SIMD4<Float>(jumping ? direction : strength(at: now), aspect, jumping ? Float(progress) : -1, trailBrightness)
        var departureUV = origin.projection(aspect: aspect)
        var arrivalUV = scene.projection(aspect: aspect)
        encoder.setRenderPipelineState(resources.pipeline)
        encoder.setFragmentBytes(&motion, length: MemoryLayout.size(ofValue: motion), index: 0)
        encoder.setFragmentBytes(&departureUV, length: MemoryLayout.size(ofValue: departureUV), index: 1)
        encoder.setFragmentBytes(&arrivalUV, length: MemoryLayout.size(ofValue: arrivalUV), index: 2)
        encoder.setFragmentTexture(resources.sky, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }

    // GPU resources are created once. The texture is read-only after upload and the main
    // actor is the sole encoder. Metal's texture protocol has no Sendable annotation.
    private nonisolated struct Optics: @unchecked Sendable {
        let pipeline: MTLRenderPipelineState
        let queue: MTLCommandQueue
        let sky: MTLTexture

        @concurrent static func prepare(_ image: CGImage) async -> Self? {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
                  let library = try? await device.makeLibrary(source: shader, options: nil) else { return nil }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "viewportVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "viewportFragment")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            guard let pipeline = try? await device.makeRenderPipelineState(descriptor: descriptor),
                  let sky = try? await MTKTextureLoader(device: device).newTexture(cgImage: image, options: [.SRGB: false])
            else { return nil }
            return Self(pipeline: pipeline, queue: queue, sky: sky)
        }

        static let shader = """
        #include <metal_stdlib>
        using namespace metal;
        struct Vertex { float4 position [[position]]; float2 uv; };
        vertex Vertex viewportVertex(uint i [[vertex_id]]) {
            float2 p = float2((i << 1) & 2, i & 2);
            return { float4(p * float2(2,-2) + float2(-1,1), 0, 1), p };
        }
        float3 plate(texture2d<float> sky, float4 rect, float2 p) {
            constexpr sampler linearSky(address::clamp_to_edge, filter::linear);
            return sky.sample(linearSky, rect.xy + clamp(p, 0.0, 1.0) * rect.zw).rgb;
        }
        // Polar coordinates keep the tracks pointed at the vanishing point. Each lane
        // advances at its own speed and grows a long tail as it approaches the glass.
        float tracks(float2 metric, float t, float lanes, float seed, float speed) {
            float theta = (atan2(metric.y, metric.x) / 6.2831853 + 0.5) * lanes;
            float rand = fract(sin((floor(theta) + seed) * 78.233) * 43758.54);
            float radius = length(metric);
            float head = 0.035 + pow(fract(rand + t * speed), 2.2) * 3.0;
            float tail = head * (0.14 + 0.40 * rand);
            float transverse = abs(fract(theta) - (0.2 + 0.6 * rand)) * max(radius, 0.09);
            float width = 1.0 - smoothstep(0.018, 0.11 + 0.07 * rand, transverse);
            return width * smoothstep(tail, mix(tail, head, 0.64), radius) * (1.0-smoothstep(head, head+0.026, radius));
        }
        fragment float4 viewportFragment(Vertex in [[stage_in]], constant float4 &lens [[buffer(0)]],
                                          constant float4 &origin [[buffer(1)]], constant float4 &dest [[buffer(2)]],
                                          texture2d<float> sky [[texture(0)]]) {
            bool jump = lens.z >= 0.0;
            float t = max(0.0, lens.z);
            float speed = jump ? smoothstep(0.0,0.35,t) * (1.0-smoothstep(0.64,1.0,t)) : 0.0;
            float power = jump ? speed : abs(lens.x);
            float2 center = float2(0.5 + (jump ? 0.075 * speed : 0.14 * power) * sign(lens.x), 0.47);
            float2 ray = in.uv - center;
            float2 metric = ray * float2(lens.y, 1.0);
            float radius = length(metric);
            float twist = lens.x * power * (jump ? 0.12 : 0.69) * exp(-1.4 * radius);
            float2 spun = float2(metric.x*cos(twist) - metric.y*sin(twist),
                                 metric.x*sin(twist) + metric.y*cos(twist)) / float2(lens.y, 1.0);
            float2 uv = center + spun / (1.0 + power * ((jump ? 0.9 : 0.16) + 0.34 * radius));
            float4 rect = jump && t < 0.5 ? origin : dest;
            float3 color = plate(sky, rect, uv);
            float2 trail = spun * power * (jump ? 0.54 : 0.20);
            float3 light = color;
            for (int i = 1; i <= 6; ++i) {
                light = max(light, plate(sky, rect, uv - trail * (float(i)/6.0)) * (1.0 - float(i)/14.0));
            }
            color = mix(color, light, power);
            if (jump) {
                float tunnel = smoothstep(0.10,0.46,t) * (1.0-smoothstep(0.55,0.9,t));
                color *= 1.0 - tunnel;
                float halo = exp(-radius * 2.4) + 0.14 * smoothstep(0.7,2.1,radius);
                color += float3(0.035,0.10,0.17) * halo * tunnel * lens.w;
                float cool = tracks(metric,t,119.0,1.7,1.55) + 0.65*tracks(metric,t,191.0,11.0,2.15);
                float hot = tracks(metric,t,77.0,41.1,1.87);
                color += speed * lens.w * (cool * float3(0.40,0.73,1.0) + hot * float3(0.95,0.90,0.83));
            } else {
                color.r = mix(color.r, plate(sky, rect, uv + trail * 0.09).r, power * 0.5);
                color.b = mix(color.b, plate(sky, rect, uv - trail * 0.09).b, power * 0.5);
            }
            return float4(color, 1);
        }
        """
    }
}
