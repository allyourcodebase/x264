const std = @import("std");

pub const BitDepth = enum { all, @"8", @"10" };

pub fn build(b: *std.Build) !void {
    const arena = b.graph.arena;
    const target = b.standardTargetOptions(.{});
    const t = target.result;
    const optimize = b.standardOptimizeOption(.{});
    const pic = b.option(bool, "pic", "Position Independent Code");
    const bit_depth = b.option(BitDepth, "bit_depth", "Bit Depth") orelse .all;
    const thread = b.option(bool, "thread", "Multithreaded encoding") orelse true;
    const strip = b.option(bool, "strip", "Omit debug information") orelse switch (optimize) {
        .debug => false,
        .fast, .safe, .small => true,
    };
    const nasm_namespace = b.createNamespace();
    const upstream = b.dependency("x264", .{});
    const common_flags: []const []const u8 = &.{
        "-std=gnu99",
        "-D_GNU_SOURCE",
        "-D__DATE__=\"\"",
        "-ffast-math",
        "-fno-tree-vectorize",
        "-fvisibility=hidden",
    };
    const lib = b.addLibrary(.{
        .name = "x264",
        .linkage = .static,
        .root_module = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .pic = pic,
            .strip = strip,
            .omit_frame_pointer = if (t.cpu.arch == .x86) true else null,
            .sanitize_c = .off,
        }),
    });
    const have_sve = have_aarch64_feat(t, .sve);
    const have_sve2 = have_aarch64_feat(t, .sve2);
    const stack_alignment: u16 = switch (t.cpu.arch) {
        .x86_64, .aarch64, .aarch64be, .riscv64 => 16,
        else => 4,
    };
    const config_h = b.addConfigHeader(.{
        .style = .blank,
        .include_path = "config.h",
        .include_guard = "X264_CONFIG_H",
    }, .{
        .HAVE_MALLOC_H = t.os.tag == .linux,
        .HAVE_X86_INLINE_ASM = t.cpu.arch.isX86() and
            !(t.cpu.arch == .x86 and optimize == .debug),
        .HAVE_MMX = have_x86_feat(t, .mmx),
        .ARCH_X86 = t.cpu.arch == .x86,
        .ARCH_X86_64 = t.cpu.arch == .x86_64,
        .SYS_LINUX = t.os.tag == .linux,
        .STACK_ALIGNMENT = stack_alignment,
        .HAVE_POSIXTHREAD = thread,
        .HAVE_CPU_COUNT = true,
        .HAVE_THREAD = thread,
        .HAVE_SYNC_FETCH_AND_ADD = true,
        .HAVE_LOG2F = true,
        .HAVE_STRTOK_R = true,
        .HAVE_CLOCK_GETTIME = true,
        .HAVE_GETAUXVAL = t.os.tag == .linux,
        .HAVE_SYSCONF = true,
        .HAVE_MMAP = t.os.tag != .windows,
        .HAVE_THP = t.os.tag == .linux and t.cpu.arch.isX86(),
        .HAVE_VECTOREXT = true,
        .fseek = .fseeko,
        .ftell = .ftello,
        .HAVE_BITDEPTH8 = bit_depth != .@"10",
        .HAVE_BITDEPTH10 = bit_depth != .@"8",
        .HAVE_GPL = true,
        .HAVE_INTERLACED = true,
        .HAVE_OPENCL = false,
        .HAVE_ALTIVEC = false,
        .HAVE_ALTIVEC_H = false,
        .HAVE_ARMV6 = false,
        .HAVE_ARMV6T2 = false,
        .HAVE_NEON = have_aarch64_feat(t, .neon),
        .HAVE_AARCH64 = t.cpu.arch.isAarch64(),
        .HAVE_BEOSTHREAD = false,
        .HAVE_WIN32THREAD = false,
        .HAVE_SWSCALE = false,
        .HAVE_LAVF = false,
        .HAVE_FFMS = false,
        .HAVE_GPAC = false,
        .HAVE_AVS = false,
        .HAVE_LSMASH = false,
        .HAVE_AS_FUNC = false,
        .HAVE_INTEL_DISPATCHER = false,
        .HAVE_MSA = false,
        .HAVE_LSX = false,
        .HAVE_WINRT = false,
        .HAVE_VSX = false,
        .HAVE_ARM_INLINE_ASM = t.cpu.arch.isArm() or t.cpu.arch.isAarch64(),
        .HAVE_ELF_AUX_INFO = false,
        .HAVE_DOTPROD = have_arm_feat(t, .dotprod) or have_aarch64_feat(t, .dotprod),
        .HAVE_I8MM = have_arm_feat(t, .i8mm) or have_aarch64_feat(t, .i8mm),
        .HAVE_SVE = have_sve,
        .HAVE_SVE2 = have_sve2,
        .HAVE_RISCV64 = t.cpu.arch == .riscv64,
        .HAVE_RVV = false,
        .HAVE_AS_ARCHEXT_DOTPROD_DIRECTIVE = false,
        .HAVE_AS_ARCHEXT_I8MM_DIRECTIVE = false,
        .HAVE_AS_ARCHEXT_SVE_DIRECTIVE = false,
        .HAVE_AS_ARCHEXT_SVE2_DIRECTIVE = false,
    });
    if (t.cpu.arch.isAarch64()) config_h.addIdent("AS_ARCH_LEVEL", asArchLevel(b, t));

    // X264_BIT_DEPTH is 8, 10, or 0 when both depths are compiled in.
    const x264_config_h = b.addConfigHeader(.{
        .style = .{ .autoconf_file = b.path("x264_config.h") },
        .include_path = "x264_config.h",
    }, .{
        .X264_BIT_DEPTH = switch (bit_depth) {
            .all => @as(i64, 0),
            .@"8" => @as(i64, 8),
            .@"10" => @as(i64, 10),
        },
    });
    const x264_config_dir = x264_config_h.getOutputDir();

    lib.root_module.addConfigHeader(config_h);
    lib.root_module.addIncludePath(upstream.path("."));
    lib.root_module.addIncludePath(x264_config_dir);

    lib.root_module.addCSourceFiles(.{
        .root = upstream.path(""),
        .files = &.{
            "common/osdep.c",
            "common/base.c",
            "common/cpu.c",
            "common/tables.c",
            "encoder/api.c",
        },
        .flags = common_flags,
    });

    const cli = b.addExecutable(.{
        .name = "x264",
        .root_module = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .strip = strip,
            .sanitize_c = .off,
        }),
    });
    cli.root_module.addCSourceFiles(.{
        .root = upstream.path(""),
        .files = &.{
            "autocomplete.c",
            "filters/filters.c",
            "filters/video/crop.c",
            "filters/video/fix_vfr_pts.c",
            "filters/video/internal.c",
            "filters/video/resize.c",
            "filters/video/select_every.c",
            "filters/video/source.c",
            "filters/video/video.c",
            "input/input.c",
            "input/raw.c",
            "input/timecode.c",
            "input/y4m.c",
            "output/flv.c",
            "output/flv_bytestream.c",
            "output/matroska.c",
            "output/matroska_ebml.c",
            "output/raw.c",
            "x264.c",
        },
        .flags = common_flags,
    });

    // These get instantiated once or twice depending on `bit_depth`.
    var lib_src_x: std.ArrayList([]const u8) = .empty;
    var cli_src_x: std.ArrayList([]const u8) = .empty;
    var lib_nasm_x: std.ArrayList([]const u8) = .empty;
    var lib_asm_x: std.ArrayList([]const u8) = .empty;

    try lib_src_x.appendSlice(arena, &.{
        "common/bitstream.c",
        "common/cabac.c",
        "common/common.c",
        "common/dct.c",
        "common/deblock.c",
        "common/frame.c",
        "common/macroblock.c",
        "common/mc.c",
        "common/mvpred.c",
        "common/pixel.c",
        "common/predict.c",
        "common/quant.c",
        "common/rectangle.c",
        "common/set.c",
        "common/vlc.c",
        "encoder/analyse.c",
        "encoder/cabac.c",
        "encoder/cavlc.c",
        "encoder/encoder.c",
        "encoder/lookahead.c",
        "encoder/macroblock.c",
        "encoder/me.c",
        "encoder/ratecontrol.c",
        "encoder/set.c",
    });
    try cli_src_x.appendSlice(arena, &.{
        "filters/video/cache.c",
        "filters/video/depth.c",
    });
    if (thread) {
        try lib_src_x.append(arena, "common/threadpool.c");
        try cli_src_x.append(arena, "input/thread.c");
    }
    switch (t.cpu.arch) {
        .x86, .x86_64 => {
            try lib_nasm_x.appendSlice(arena, if (t.cpu.arch == .x86) &.{
                "common/x86/dct-32.asm",
                "common/x86/pixel-32.asm",
            } else &.{
                "common/x86/dct-64.asm",
                "common/x86/trellis-64.asm",
            });
            try lib_nasm_x.appendSlice(arena, &.{
                "common/x86/bitstream-a.asm",
                "common/x86/const-a.asm",
                "common/x86/cabac-a.asm",
                "common/x86/dct-a.asm",
                "common/x86/deblock-a.asm",
                "common/x86/mc-a.asm",
                "common/x86/mc-a2.asm",
                "common/x86/pixel-a.asm",
                "common/x86/predict-a.asm",
                "common/x86/quant-a.asm",
            });
            try lib_src_x.appendSlice(arena, &.{
                "common/x86/mc-c.c",
                "common/x86/predict-c.c",
            });
            if (nasmExe(nasm_namespace, &lib.step)) |nasm_exe| {
                lib.root_module.addObjectFile(
                    runNasm(b, nasm_exe, upstream, "common/x86/cpu-a.asm", t, strip, .all, stack_alignment),
                );
            }
        },
        .aarch64, .aarch64be => {
            try lib_asm_x.appendSlice(arena, &.{
                "common/aarch64/bitstream-a.S",
                "common/aarch64/cabac-a.S",
                "common/aarch64/dct-a.S",
                "common/aarch64/deblock-a.S",
                "common/aarch64/mc-a.S",
                "common/aarch64/pixel-a.S",
                "common/aarch64/predict-a.S",
                "common/aarch64/quant-a.S",
            });
            if (have_sve) {
                try lib_asm_x.appendSlice(arena, &.{
                    "common/aarch64/dct-a-sve.S",
                    "common/aarch64/deblock-a-sve.S",
                    "common/aarch64/mc-a-sve.S",
                    "common/aarch64/pixel-a-sve.S",
                });
            }
            if (have_sve2) {
                try lib_asm_x.appendSlice(arena, &.{
                    "common/aarch64/dct-a-sve2.S",
                });
            }
            try lib_src_x.appendSlice(arena, &.{
                "common/aarch64/asm-offsets.c",
                "common/aarch64/mc-c.c",
                "common/aarch64/predict-c.c",
            });
        },
        else => {},
    }
    switch (bit_depth) {
        .@"8" => {},
        .@"10", .all => {
            const unprefixed_flags = common_flags ++ .{ "-DHIGH_BIT_DEPTH=1", "-DBIT_DEPTH=10" };
            const flags = if (t.ofmt == .macho) (unprefixed_flags ++ .{"-DPREFIX"}) else unprefixed_flags;

            lib.root_module.addCSourceFiles(.{
                .root = upstream.path(""),
                .files = lib_src_x.items,
                .flags = flags,
            });

            cli.root_module.addCSourceFiles(.{
                .root = upstream.path(""),
                .files = cli_src_x.items,
                .flags = flags,
            });

            if (lib_nasm_x.items.len != 0) {
                if (nasmExe(nasm_namespace, &lib.step)) |nasm_exe| {
                    for (lib_nasm_x.items) |input_file| {
                        lib.root_module.addObjectFile(
                            runNasm(b, nasm_exe, upstream, input_file, t, strip, .@"10", stack_alignment),
                        );
                    }
                    lib.root_module.addObjectFile(
                        runNasm(b, nasm_exe, upstream, "common/x86/sad16-a.asm", t, strip, .@"10", stack_alignment),
                    );
                }
            }

            lib.root_module.addCSourceFiles(.{
                .root = upstream.path(""),
                .files = lib_asm_x.items,
                .flags = flags,
            });
        },
    }
    switch (bit_depth) {
        .@"10" => {},
        .@"8", .all => {
            const unprefixed_flags = common_flags ++ .{ "-DHIGH_BIT_DEPTH=0", "-DBIT_DEPTH=8" };
            const flags = if (t.ofmt == .macho) (unprefixed_flags ++ .{"-DPREFIX"}) else unprefixed_flags;

            lib.root_module.addCSourceFiles(.{
                .root = upstream.path(""),
                .files = lib_src_x.items,
                .flags = flags,
            });

            cli.root_module.addCSourceFiles(.{
                .root = upstream.path(""),
                .files = cli_src_x.items,
                .flags = flags,
            });

            if (lib_nasm_x.items.len != 0) {
                if (nasmExe(nasm_namespace, &lib.step)) |nasm_exe| {
                    for (lib_nasm_x.items) |input_file| {
                        lib.root_module.addObjectFile(
                            runNasm(b, nasm_exe, upstream, input_file, t, strip, .@"8", stack_alignment),
                        );
                    }
                    lib.root_module.addObjectFile(
                        runNasm(b, nasm_exe, upstream, "common/x86/sad-a.asm", t, strip, .@"8", stack_alignment),
                    );
                }
            }

            lib.root_module.addCSourceFiles(.{
                .root = upstream.path(""),
                .files = lib_asm_x.items,
                .flags = flags,
            });
        },
    }

    lib.installHeader(upstream.path("x264.h"), "x264.h");
    lib.installHeader(x264_config_h.getOutputFile(), "x264_config.h");
    b.installArtifact(lib);

    cli.root_module.addConfigHeader(config_h);
    cli.root_module.addIncludePath(upstream.path("."));
    cli.root_module.addIncludePath(x264_config_dir);
    cli.root_module.linkLibrary(lib);
    b.installArtifact(cli);
}

fn runNasm(
    b: *std.Build,
    nasm_exe: *std.Build.Step.Compile,
    upstream: *std.Build.Dependency,
    input_file: []const u8,
    t: std.Target,
    strip: bool,
    bit_depth: BitDepth,
    stack_alignment: u16,
) std.Build.LazyPath {
    const nasm_run = b.addRunArtifact(nasm_exe);
    addNasmArgs(nasm_run, upstream, t, strip, bit_depth, stack_alignment);

    const output_basename = basenameNewExtension(b, input_file, switch (bit_depth) {
        .all => ".o",
        .@"8" => "-8.o",
        .@"10" => "-10.o",
    });
    nasm_run.addArgs(&.{"-o"});
    const object_path = nasm_run.addOutputFileArg(output_basename);
    nasm_run.addFileArg(upstream.path(input_file));
    return object_path;
}

fn addNasmArgs(
    run: *std.Build.Step.Run,
    upstream: *std.Build.Dependency,
    t: std.Target,
    strip: bool,
    bit_depth: BitDepth,
    stack_alignment: u16,
) void {
    run.addArgs(&.{"-I"});
    run.addDirectoryArg2(upstream.path("."), .{});

    const stack_alignment_arg = run.step.owner.fmt("-DSTACK_ALIGNMENT={d}", .{stack_alignment});

    switch (t.cpu.arch) {
        .x86 => {
            run.addArgs(&.{ "-DARCH_X86=1", "-DARCH_X86_64=0", stack_alignment_arg, "-I" });
            run.addDirectoryArg2(upstream.path("common/x86/"), .{});
            switch (t.ofmt) {
                .macho => run.addArgs(&.{ "-f", "macho32", "-DPREFIX" }),
                .coff => run.addArgs(&.{ "-f", "win32", "-DPREFIX" }),
                else => {
                    run.addArgs(&.{ "-f", "elf32" });
                    if (!strip) run.addArgs(&.{ "-g", "-F", "dwarf" });
                },
            }
        },
        .x86_64 => {
            run.addArgs(&.{ "-DARCH_X86_64=1", stack_alignment_arg, "-I" });
            run.addDirectoryArg2(upstream.path("common/x86/"), .{});
            switch (t.ofmt) {
                .macho => run.addArgs(&.{ "-f", "macho64", "-DPREFIX" }),
                .coff => run.addArgs(&.{ "-f", "win64" }),
                else => {
                    run.addArgs(&.{ "-f", "elf64" });
                    if (!strip) run.addArgs(&.{ "-g", "-F", "dwarf" });
                },
            }
        },
        else => unreachable,
    }

    switch (bit_depth) {
        .all => {},
        .@"8" => run.addArgs(&.{ "-DBIT_DEPTH=8", "-Dprivate_prefix=x264_8" }),
        .@"10" => run.addArgs(&.{ "-DBIT_DEPTH=10", "-Dprivate_prefix=x264_10" }),
    }
}

fn basenameNewExtension(b: *std.Build, path: []const u8, new_extension: []const u8) []const u8 {
    const basename = std.fs.path.basename(path);
    const ext = std.fs.path.extension(basename);
    return b.fmt("{s}{s}", .{ basename[0 .. basename.len - ext.len], new_extension });
}

fn have_x86_feat(t: std.Target, feat: std.Target.x86.Feature) bool {
    return switch (t.cpu.arch) {
        .x86, .x86_64 => std.Target.x86.featureSetHas(t.cpu.features, feat),
        else => false,
    };
}

fn have_aarch64_feat(t: std.Target, feat: std.Target.aarch64.Feature) bool {
    return switch (t.cpu.arch) {
        .aarch64,
        .aarch64_be,
        => std.Target.aarch64.featureSetHas(t.cpu.features, feat),

        else => false,
    };
}

fn have_arm_feat(t: std.Target, feat: std.Target.arm.Feature) bool {
    return switch (t.cpu.arch) {
        .arm, .armeb => std.Target.arm.featureSetHas(t.cpu.features, feat),
        else => false,
    };
}

fn nasmExe(b: *std.Build, step: *std.Build.Step) ?*std.Build.Step.Compile {
    const nasm_dep = b.dependencyStep(step, "nasm", .{ .optimize = .fast }) orelse return null;
    return nasm_dep.artifact("nasm");
}

fn asArchLevel(b: *std.Build, t: std.Target) []const u8 {
    const prefix = if (have_aarch64_feat(t, .v9_6a))
        "armv9.6-a"
    else if (have_aarch64_feat(t, .v9_5a))
        "armv9.5-a"
    else if (have_aarch64_feat(t, .v9_4a))
        "armv9.4-a"
    else if (have_aarch64_feat(t, .v9_3a))
        "armv9.3-a"
    else if (have_aarch64_feat(t, .v9_2a))
        "armv9.2-a"
    else if (have_aarch64_feat(t, .v9_1a))
        "armv9.1-a"
    else if (have_aarch64_feat(t, .v8_9a))
        "armv8.9-a"
    else if (have_aarch64_feat(t, .v8_8a))
        "armv8.8-a"
    else if (have_aarch64_feat(t, .v8_7a))
        "armv8.6-a"
    else if (have_aarch64_feat(t, .v8_6a))
        "armv8.6-a"
    else if (have_aarch64_feat(t, .v8_5a))
        "armv8.5-a"
    else if (have_aarch64_feat(t, .v8_4a))
        "armv8.4-a"
    else if (have_aarch64_feat(t, .v8_3a))
        "armv8.3-a"
    else if (have_aarch64_feat(t, .v8_2a))
        "armv8.2-a"
    else if (have_aarch64_feat(t, .v8_1a))
        "armv8.1-a"
    else
        "armv8-a";

    const crc = if (have_aarch64_feat(t, .crc)) "+crc" else "";

    return b.fmt("{s}{s}", .{ prefix, crc });
}
