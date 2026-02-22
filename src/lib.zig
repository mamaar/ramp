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

        const SampleTuple = struct {
            lowerBound: usize,
            start: ControlPoint,
            end: ControlPoint,
        };

        const zero = mem.zeroes(ControlPoint);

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

        pub fn getPoint(self: *const @This(), pointIndex: usize) ControlPoint {
            if (self.controlPoints.items.len == 0) {
                return zero;
            }

            // Return the actual point if the index is valid
            if (pointIndex >= 0 and pointIndex < self.controlPoints.items.len) {
                return self.controlPoints.items[pointIndex];
            }

            return switch (self.extrapolationType) {
                .clamp => {
                    if (pointIndex < 0) {
                        return self.controlPoints.items[0];
                    } else {
                        return self.controlPoints.getLast();
                    }
                },
            };
        }

        pub fn sample(self: *const @This(), t: Time) ?Value {
            if (self.controlPoints.items.len == 0) {
                return null;
            }

            const cursor = self.currentTuple(t);

            return switch (self.segmentType) {
                .linear => self.sampleLinear(t, cursor),
            };
        }

        fn sampleLinear(_: *const @This(), t: Time, cursor: SampleTuple) Value {
            const timeRange = cursor.end.time - cursor.start.time;
            const valueRange = cursor.end.value - cursor.start.value;
            const sampleOverTime = valueRange / timeRange * (t - cursor.start.time);
            return cursor.start.value + sampleOverTime;
        }

        fn currentTuple(self: *const @This(), t: Time) SampleTuple {
            const lowerBound = sort.lowerBound(ControlPoint, self.controlPoints.items, t, compareControlPoints);
            const start = self.getPoint(lowerBound - 1);
            const end = self.getPoint(lowerBound);

            return .{
                .lowerBound = lowerBound,
                .start = start,
                .end = end,
            };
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
