import CoreMotion
import simd

/// Pure geometry for the laser pointer (kept apart so it can be tested on the Mac).
enum LaserMath {
    struct Angles {
        var yaw: Double    // radians, counter-clockwise seen from above
        var pitch: Double  // radians, up is positive
    }

    /// Direction of the phone's top edge in a world frame whose Z axis points up.
    static func angles(of q: CMQuaternion) -> Angles {
        let rotation = simd_quatd(ix: q.x, iy: q.y, iz: q.z, r: q.w)
        let top = rotation.act(SIMD3<Double>(0, 1, 0))
        return Angles(yaw: atan2(top.y, top.x), pitch: asin(min(max(top.z, -1), 1)))
    }

    /// Position on screen (0…1 from the top-left) for the given angles, relative to `reference`.
    static func position(_ a: Angles, reference r: Angles, spanDegrees: Double, aspect: Double) -> SIMD2<Double> {
        let spanX = spanDegrees * .pi / 180
        let spanY = spanX / max(aspect, 0.2)
        var dYaw = a.yaw - r.yaw
        if dYaw > .pi { dYaw -= 2 * .pi }
        if dYaw < -.pi { dYaw += 2 * .pi }
        // Turning right lowers the counter-clockwise yaw → dot moves right.
        return SIMD2(0.5 - dYaw / spanX, 0.5 - (a.pitch - r.pitch) / spanY)
    }
}
