//! Shared data models for vertcut.

pub const TrackPoint = struct {
    lat: f64,
    lon: f64,
    ele: ?f64 = null, // meters; null if absent
    time: ?i64 = null, // unix seconds; null if absent
};

pub const Lap = struct {
    index: usize,
    distance_m: f64,
    gain_m: f64,
    duration_s: ?i64,
};

pub const Summary = struct {
    point_count: usize,
    distance_m: f64,
    gain_m: f64,
    loss_m: f64,
    ele_min: ?f64,
    ele_max: ?f64,
    elapsed_s: ?i64,
    grade_avg: f64, // percent
    grade_max: f64, // percent
    steep_pct: f64, // % of distance above steep threshold
    laps: []const Lap,
};

/// How laps are split: by accumulated distance, or by accumulated time.
pub const LapSpec = union(enum) {
    distance_m: f64,
    duration_s: i64,
};

pub const Config = struct {
    threshold_m: f64 = 3.0,
    steep_pct: f64 = 10.0,
    lap_by: ?LapSpec = null,
    profile_path: ?[]const u8 = null,
    json: bool = false,
};

pub const VertcutError = error{
    FileNotFound,
    ParseError,
    InvalidArg,
    OutputNotWritable,
    NoTrackPoints,
};
