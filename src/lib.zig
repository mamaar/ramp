const std = @import("std");
const math = std.math;
const mem = std.mem;
const sort = std.sort;

const Allocator = mem.Allocator;

pub const SegmentType = enum {
    linear,
};

pub const ExtrapolationType = enum {
    clamp,
};

pub fn Ramp(comptime Time: type, comptime Value: type) type {
    return struct {
        allocator: Allocator,
        segmentType: SegmentType,
        extrapolationType: ExtrapolationType,
        controlPoints: std.ArrayList(ControlPoint),

        const ControlPoint = struct {
            time: Time,
            value: Value,
        };

        fn compareControlPoints(t: Time, cp: ControlPoint) math.Order {
            return math.order(t, cp.time);
        }

        pub fn init(allocator: Allocator, segmentType: SegmentType, extrapolationType: ExtrapolationType) @This() {
            return .{
                .allocator = allocator,
                .segmentType = segmentType,
                .extrapolationType = extrapolationType,
                .controlPoints = std.ArrayList(ControlPoint).empty,
            };
        }

        pub fn deinit(self: *@This()) void {
            self.controlPoints.deinit(self.allocator);
        }

        pub fn addPoint(self: *@This(), point: ControlPoint) !void {
            if (self.controlPoints.items.len == 0) {
                return try self.controlPoints.append(self.allocator, point);
            }

            const lowerBound = sort.lowerBound(ControlPoint, self.controlPoints.items, point.time, compareControlPoints);

            // The given time is greater than the last control point.
            if (lowerBound == self.controlPoints.items.len) {
                return try self.controlPoints.append(self.allocator, point);
            }

            // The given time is equal to the last control point so we don't add a new point at the same time.
            // Instead we update the existing control point.
            if (self.controlPoints.items[lowerBound].time == point.time) {
                self.controlPoints.items[lowerBound] = point;
                return;
            }

            return try self.controlPoints.insert(self.allocator, lowerBound, point);
        }

        pub fn sample(self: *const @This(), t: Time) ?Value {
            if (self.controlPoints.items.len == 0) {
                return null;
            }

            // The lower bound is the index of the first control point that is greater or equal to the given time.
            const lowerBound = sort.lowerBound(ControlPoint, self.controlPoints.items, t, compareControlPoints);

            // So if the give time is less than the first control point,
            // we need to evaluate the extrapolation strategy at the beginning of the ramp.
            if (lowerBound == 0) {
                return switch (self.extrapolationType) {
                    .clamp => self.controlPoints.items[lowerBound].value,
                };
            }

            // When no such item exists, the lower bound is the length of the control points array and
            // we need to evaluate the extrapolation strategy on the end of the ramp.
            if (lowerBound == self.controlPoints.items.len) {
                return switch (self.extrapolationType) {
                    .clamp => self.controlPoints.items[lowerBound - 1].value,
                };
            }

            return switch (self.segmentType) {
                .linear => self.sampleLinear(lowerBound, t),
            };
        }

        fn sampleLinear(self: *const @This(), lowerBound: usize, t: Time) Value {
            const start = self.controlPoints.items[lowerBound - 1];
            const end = self.controlPoints.items[lowerBound];
            const timeRange = end.time - start.time;
            const valueRange = end.value - start.value;
            const sampleOverTime = valueRange / timeRange * (t - start.time);
            return start.value + sampleOverTime;
        }
    };
}

test "add point" {
    const allocator = std.testing.allocator;
    var r = Ramp(f32, f32).init(allocator, .linear, .clamp);
    defer r.deinit();

    try r.addPoint(.{ .time = 0.0, .value = 0.0 });
    try r.addPoint(.{ .time = 1.0, .value = 1.0 });
    try r.addPoint(.{ .time = 0.5, .value = 0.5 });

    try std.testing.expectEqual(3, r.controlPoints.items.len);

    try std.testing.expectEqual(0.0, r.controlPoints.items[0].value);
    try std.testing.expectEqual(0.5, r.controlPoints.items[1].value);
    try std.testing.expectEqual(1.0, r.controlPoints.items[2].value);

    // Insert a point at a time that we already have updates the existing control point.
    try r.addPoint(.{ .time = 1.0, .value = 100.0 });
    try std.testing.expectEqual(3, r.controlPoints.items.len);
    try std.testing.expectEqual(100.0, r.controlPoints.items[2].value);
}

test "sample linear clamp" {
    const allocator = std.testing.allocator;
    var r = Ramp(f32, f32).init(allocator, .linear, .clamp);
    defer r.deinit();

    // No control points return null
    try std.testing.expectEqual(null, r.sample(0.5));

    try r.addPoint(.{ .time = 0.0, .value = 0.0 });
    try r.addPoint(.{ .time = 1.0, .value = 2.0 });
    try r.addPoint(.{ .time = 2.0, .value = 4.0 });
    try r.addPoint(.{ .time = 3.0, .value = 6.0 });

    try std.testing.expectEqual(1.0, r.sample(0.5).?);
    try std.testing.expectEqual(3.0, r.sample(1.5).?);
    try std.testing.expectEqual(5.5, r.sample(2.75).?);
}
