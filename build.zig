const std = @import("std");

pub const BitDepth = enum { all, @"8", @"10" };

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const pic = b.option(bool, "pic", "Position Independent Code");
    const bit_depth = b.option(BitDepth, "bit_depth", "Bit Depth") orelse .all;
    const upstream = b.dependency("x264", .{});
    const lib = b.addLibrary(.{
        .name = "x264",
        .linkage = .static,
        .root_module = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .pic = pic,
        }),
    });
    const config_h = b.addConfigHeader(.{
        .style = .blank,
        .include_path = "config.h",
        .include_guard = "X264_CONFIG_H",
    }, .{
        .HAVE_MALLOC_H = true,
        .HAVE_X86_INLINE_ASM = true,
        .HAVE_MMX = true,
        .ARCH_X86_64 = true,
        .SYS_LINUX = true,
        .STACK_ALIGNMENT = 64,
        .HAVE_POSIXTHREAD = true,
        .HAVE_CPU_COUNT = true,
        .HAVE_THREAD = true,
        .HAVE_SYNC_FETCH_AND_ADD = true,
        .HAVE_LOG2F = true,
        .HAVE_STRTOK_R = true,
        .HAVE_CLOCK_GETTIME = true,
        .HAVE_GETAUXVAL = true,
        .HAVE_SYSCONF = true,
        .HAVE_MMAP = true,
        .HAVE_THP = true,
        .HAVE_VECTOREXT = true,
        .fseek = .fseeko,
        .ftell = .ftello,
        .HAVE_BITDEPTH8 = true,
        .HAVE_BITDEPTH10 = true,
        .HAVE_GPL = true,
        .HAVE_INTERLACED = true,
        .HAVE_OPENCL = false,
        .HAVE_ALTIVEC = false,
        .HAVE_ALTIVEC_H = false,
        .HAVE_ARMV6 = false,
        .HAVE_ARMV6T2 = false,
        .HAVE_NEON = false,
        .HAVE_AARCH64 = false,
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
        .HAVE_ARM_INLINE_ASM = false,
        .HAVE_ELF_AUX_INFO = false,
        .HAVE_DOTPROD = false,
        .HAVE_I8MM = false,
        .HAVE_SVE = false,
        .HAVE_SVE2 = false,
        .HAVE_RISCV64 = false,
        .HAVE_RVV = false,
        .HAVE_AS_ARCHEXT_DOTPROD_DIRECTIVE = false,
        .HAVE_AS_ARCHEXT_I8MM_DIRECTIVE = false,
        .HAVE_AS_ARCHEXT_SVE_DIRECTIVE = false,
        .HAVE_AS_ARCHEXT_SVE2_DIRECTIVE = false,
    });
    lib.root_module.addConfigHeader(config_h);
    lib.root_module.addIncludePath(upstream.path("."));

    const common_flags: []const []const u8 = &.{
        "-std=gnu99",
        "-D_GNU_SOURCE",
        "-ffast-math",
        "-fno-tree-vectorize",
        "-fvisibility=hidden",
    };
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

    // These get instantiated once or twice depending on `bit_depth`.
    const srcs_x: []const []const u8 = &.{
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
    };
    switch (bit_depth) {
        .@"8" => {},
        .@"10", .all => lib.root_module.addCSourceFiles(.{
            .root = upstream.path(""),
            .files = srcs_x,
            .flags = common_flags ++ .{ "-DHIGH_BIT_DEPTH=1", "-DBIT_DEPTH=10" },
        }),
    }
    switch (bit_depth) {
        .@"10" => {},
        .@"8", .all => lib.root_module.addCSourceFiles(.{
            .root = upstream.path(""),
            .files = srcs_x,
            .flags = common_flags ++ .{ "-DHIGH_BIT_DEPTH=0", "-DBIT_DEPTH=8" },
        }),
    }
    lib.installHeader(upstream.path("x264.h"), "x264.h");
    lib.installHeader(b.path("x264_config.h"), "x264_config.h");
    b.installArtifact(lib);

    const cli = b.addExecutable(.{
        .name = "x264",
        .root_module = b.createModule(.{
            .target = target,
            .optimize = optimize,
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
        .flags = &.{
            "-std=gnu99",
            "-D_GNU_SOURCE",
            "-ffast-math",
            "-fno-tree-vectorize",
            "-fvisibility=hidden",
        },
    });
    cli.root_module.addIncludePath(upstream.path("."));
    cli.root_module.linkLibrary(lib);
    b.installArtifact(cli);
}
