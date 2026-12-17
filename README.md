# x264

This is [x264](https://www.videolan.org/developers/x264.html),
packaged for [Zig](https://ziglang.org/).

## Usage

1. Update `build.zig.zon`:

```
zig fetch --save git+https://github.com/allyourcodebase/x264#1.0.x
```

2. Update `build.zig`:

```zig
if (b.systemIntegrationOption("x264", .{})) {
    exe.root_module.linkSystemLibrary("x264", .{});
} else {
    const x264_dep = b.dependency("x264", .{
        .target = target,
        .optimize = optimize,
    });
    exe.linkLibrary(x264_dep.compilation(.{ .name = "x264", .kind = .lib }));
}
```
