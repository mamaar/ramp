# Ramp

A Zig library for interpolating values over time using control points.

## Overview

A ramp is a set of sorted control points that maps a time value to an output value. Between control points, values are interpolated. Outside the range of control points, values are extrapolated according to a configurable strategy.

```mermaid
---
config:
  themeVariables:
    xyChart:
      plotColorPalette: "#4c8eda"
---
xychart-beta
    x-axis "Time" 0 --> 1
    y-axis "Value" 0 --> 1
    line [0, 0.5, 0.5, 0.5, 1]
```

`Ramp` is parameterized by `Time` and `Value` types, both of which must support standard arithmetic operations (typically `f32` or `f64`).

## Usage

### Creating a ramp

```zig
const std = @import("std");
const ramp = @import("ramp");

var r = ramp.Ramp(f32, f32).init(allocator, .linear, .clamp);
defer r.deinit();
```

### Adding control points

`addPoint` inserts a control point while keeping the list sorted by time. If a point with the same time already exists, its value is updated instead of inserting a duplicate.

```zig
try r.addPoint(.{ .time = 0.0, .value = 0.0 });
try r.addPoint(.{ .time = 1.0, .value = 2.0 });
try r.addPoint(.{ .time = 2.0, .value = 4.0 });

// Updating an existing point:
try r.addPoint(.{ .time = 1.0, .value = 5.0 }); // replaces the value at time 1.0
```

### Sampling values

`sample` returns the interpolated (or extrapolated) value at any time, or `null` if no control points have been added.

```zig
const v = r.sample(0.5) orelse 0.0; // 1.0 — halfway between (0, 0) and (1, 2)
```

## Interpolation & Extrapolation

| Segment type | Behavior |
|--------------|----------|
| `linear` | Straight-line interpolation between adjacent control points |

| Extrapolation type | Behavior |
|--------------------|----------|
| `clamp` | Returns the value of the nearest control point |
