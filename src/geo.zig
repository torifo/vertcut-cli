//! Great-circle distance between lat/lon points.
const std = @import("std");
const TrackPoint = @import("types.zig").TrackPoint;

const earth_radius_m: f64 = 6_371_000.0;

fn radians(deg: f64) f64 {
    return deg * std.math.pi / 180.0;
}

/// Haversine distance in meters between two coordinates given in degrees.
pub fn haversine(lat1: f64, lon1: f64, lat2: f64, lon2: f64) f64 {
    const phi1 = radians(lat1);
    const phi2 = radians(lat2);
    const dphi = radians(lat2 - lat1);
    const dlambda = radians(lon2 - lon1);

    const sin_dphi = @sin(dphi / 2.0);
    const sin_dlambda = @sin(dlambda / 2.0);
    const a = sin_dphi * sin_dphi +
        @cos(phi1) * @cos(phi2) * sin_dlambda * sin_dlambda;
    const c = 2.0 * std.math.atan2(@sqrt(a), @sqrt(1.0 - a));
    return earth_radius_m * c;
}

/// Total great-circle distance (meters) along a sequence of points.
pub fn totalDistance(points: []const TrackPoint) f64 {
    if (points.len < 2) return 0.0;
    var sum: f64 = 0.0;
    var prev = points[0];
    for (points[1..]) |p| {
        sum += haversine(prev.lat, prev.lon, p.lat, p.lon);
        prev = p;
    }
    return sum;
}

test "haversine: identical points is zero" {
    try std.testing.expectEqual(@as(f64, 0.0), haversine(35.0, 139.0, 35.0, 139.0));
}

test "haversine: known pair within 0.1%" {
    // London (51.5074, -0.1278) to Paris (48.8566, 2.3522).
    // Reference great-circle distance ~= 343556 m.
    const d = haversine(51.5074, -0.1278, 48.8566, 2.3522);
    const reference: f64 = 343_556.0;
    const rel_err = @abs(d - reference) / reference;
    try std.testing.expect(rel_err < 0.001);
}

test "haversine: one degree of latitude ~= 111.19 km" {
    // One degree of latitude is ~111195 m on a sphere of this radius.
    const d = haversine(0.0, 0.0, 1.0, 0.0);
    const reference: f64 = 111_195.0;
    const rel_err = @abs(d - reference) / reference;
    try std.testing.expect(rel_err < 0.001);
}
