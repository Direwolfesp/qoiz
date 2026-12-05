const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

pub const Decoder = @import("Decoder.zig");

pub const Image = struct {
    width: u32,
    height: u32,
    /// The output pixel format
    format: Decoder.OutputFormat,
    /// All pixels in the desired `format`.
    /// Represented row by row, left to right, top to bottom.
    pixels: []const u8,

    pub fn deinit(self: *Image, gpa: Allocator) void {
        gpa.free(self.pixels);
        self.* = undefined;
    }
};

/// Global. This message is present after a decoding error
pub var err_msg: ?[]const u8 = null;

pub fn loadImagesFromDir(io: Io, gpa: Allocator, dirname: []const u8, format: Decoder.OutputFormat) !?[]Image {
    var images: std.ArrayList(Image) = .empty;
    errdefer {
        for (images.items) |*image| image.deinit(gpa);
        images.deinit(gpa);
    }

    const dir = try Io.Dir.cwd().openDir(io, dirname, .{ .iterate = true });
    defer dir.close(io);

    var dir_iter = dir.iterate();
    while (try dir_iter.next(io)) |entry| switch (entry.kind) {
        .file => {
            if (!std.mem.eql(u8, Io.Dir.path.extension(entry.name), ".qoi")) continue;
            var path_buf: [Io.Dir.max_path_bytes]u8 = undefined;
            var path_writer: Io.Writer = .fixed(&path_buf);
            path_writer.print("{f}", .{
                Io.Dir.path.fmtJoin(&.{ dirname, entry.name }),
            }) catch unreachable;
            var image = try loadImage(io, gpa, path_writer.buffered(), format);
            errdefer image.deinit(gpa);
            try images.append(gpa, image);
            std.log.debug("loaded image {q}", .{path_writer.buffered()});
        },
        else => continue,
    };

    return if (images.items.len == 0)
        null
    else
        try images.toOwnedSlice(gpa);
}

pub fn loadImage(io: Io, gpa: Allocator, path: []const u8, format: Decoder.OutputFormat) !Image {
    const file = try Io.Dir.cwd().openFile(io, path, .{});
    defer file.close(io);

    var read_buf: [2048]u8 = undefined;
    var file_reader = file.reader(io, &read_buf);

    var aw: Io.Writer.Allocating = .init(gpa);
    errdefer aw.deinit();

    var dec: Decoder = .init(&file_reader.interface);
    const metadata = dec.decode(&aw.writer, .{ .output_format = format }) catch |err| {
        err_msg = dec.error_msg;
        return err;
    };

    return .{
        .format = format,
        .height = metadata.height,
        .width = metadata.width,
        .pixels = try aw.toOwnedSlice(),
    };
}

/// Supported encoded channels in qoi format
pub const Channels = enum(u8) {
    rgb = 3,
    rgba = 4,
};

pub const Colorspace = enum(u8) {
    /// sRGB with linear alpha
    srgb = 0,
    /// all channels linear
    all = 1,
};

const RgbChunk = extern struct {
    tag: u8 = RgbChunk.Tag,
    red: u8,
    green: u8,
    blue: u8,

    const Tag: u8 = 0b11111110;

    pub fn format(self: RgbChunk, out: *Io.Writer) Io.Writer.Error!void {
        return out.print("rgb({d},{d},{d})", .{ self.red, self.green, self.blue });
    }
};

const RgbaChunk = extern struct {
    tag: u8 = RgbaChunk.Tag,
    red: u8,
    green: u8,
    blue: u8,
    alpha: u8,

    const Tag: u8 = 0b11111111;

    pub fn format(self: RgbaChunk, out: *Io.Writer) Io.Writer.Error!void {
        return out.print("rgba({d},{d},{d},{d})", .{ self.red, self.green, self.blue, self.alpha });
    }
};

const IndexChunk = packed struct(u8) {
    /// Encoders must not issue more than 1 consecutive Index chunks
    /// to the same index (use Run instead). 0..63
    index: u6,
    tag: u2 = IndexChunk.Tag,

    const Tag: u2 = 0b00;

    pub fn format(self: IndexChunk, out: *Io.Writer) Io.Writer.Error!void {
        return out.print("index({d})", .{self.index});
    }
};

/// Diffs are applied using wraparound add to the RGB values.
/// Diffs are stored with a bias of 2.
const DiffChunk = packed struct(u8) {
    blue: u2,
    green: u2,
    red: u2,
    tag: u2 = DiffChunk.Tag,

    const Tag: u2 = 0b01;

    pub fn redDiff(self: DiffChunk) u8 {
        return @as(u8, self.red) -% 2;
    }

    pub fn greenDiff(self: DiffChunk) u8 {
        return @as(u8, self.green) -% 2;
    }

    pub fn blueDiff(self: DiffChunk) u8 {
        return @as(u8, self.blue) -% 2;
    }

    test "Diff bias calculation" {
        const diff: DiffChunk = .{
            .red = 0b00,
            .green = 0b11,
            .blue = 0b01,
        };
        try std.testing.expectEqual(254, diff.redDiff());
        try std.testing.expectEqual(1, diff.greenDiff());
        try std.testing.expectEqual(255, diff.blueDiff());
    }

    pub fn format(self: DiffChunk, out: *Io.Writer) Io.Writer.Error!void {
        return out.print("diff({d},{d},{d})", .{
            self.redDiff(),
            self.greenDiff(),
            self.blueDiff(),
        });
    }
};

const LumaChunk = packed struct(u16) {
    // ---- Byte[0] ----
    // lsb to msb
    green: u6,
    tag: u2 = LumaChunk.Tag,

    // ---- Byte[1] ----
    // lsb to msb
    blue: u4,
    red: u4,

    const Tag: u2 = 0b10;

    /// bias of 32
    pub fn greenDiff(self: LumaChunk) u8 {
        return @as(u8, self.green) -% 32;
    }

    /// bias of 8
    /// dred_green = (cur_px.red - prev_px.red) - (cur_px.green - prev_px.green)
    pub fn redDiff(self: LumaChunk) u8 {
        return (@as(u8, self.red) -% 8) +% self.greenDiff();
    }

    /// bias of 8
    /// dblue_green = (cur_px.blue - prev_px.blue) - (cur_px.green - prev_px.green)
    pub fn blueDiff(self: LumaChunk) u8 {
        return (@as(u8, self.blue) -% 8) +% self.greenDiff();
    }

    test "Luma bias calculation" {
        const luma: LumaChunk = .{
            .green = 35,
            .red = 6,
            .blue = 10,
        };

        try std.testing.expectEqual(3, luma.greenDiff());
        try std.testing.expectEqual(1, luma.redDiff());
        try std.testing.expectEqual(5, luma.blueDiff());
    }

    pub fn format(self: LumaChunk, out: *Io.Writer) Io.Writer.Error!void {
        return out.print("luma({d},{d},{d})", .{
            self.green,
            self.red,
            self.blue,
        });
    }
};

const RunChunk = packed struct(u8) {
    /// run-length repeating the previous pixel: 1..62
    /// Bias of -1. (63, 64 are illegal)
    run: u6,
    tag: u2 = RunChunk.Tag,

    const Tag: u2 = 0b11;

    pub fn getRun(self: RunChunk) u6 {
        return self.run + 1;
    }

    pub fn format(self: RunChunk, out: *Io.Writer) Io.Writer.Error!void {
        return out.print("run(x{d})", .{self.getRun()});
    }
};

pub const Chunk = union(enum) {
    rgb: RgbChunk,
    rgba: RgbaChunk,
    index: IndexChunk,
    diff: DiffChunk,
    luma: LumaChunk,
    run: RunChunk,

    pub fn format(self: Chunk, out: *Io.Writer) Io.Writer.Error!void {
        return switch (self) {
            inline else => |chunk| out.print("{f}", .{chunk}),
        };
    }

    pub const Iterator = struct {
        r: *Io.Reader,

        pub fn init(r: *Io.Reader) Iterator {
            return .{ .r = r };
        }

        const end_trailer = [8]u8{
            0x00, 0x00, 0x00,
            0x00, 0x00, 0x00,
            0x00, 0x01,
        };

        pub fn next(self: *Iterator) ?Chunk {
            // End of stream marker. Not really necessary
            // as the decoder will already stop when all pixels
            // are done.
            const arr = self.r.peekArray(end_trailer.len) catch return null;
            if (std.mem.eql(u8, &end_trailer, arr)) {
                return null;
            }

            const first_byte = self.r.peekByte() catch return null;
            const two_bits: u2 = @truncate(first_byte >> 6);

            switch (first_byte) {
                RgbChunk.Tag => {
                    const rgb = self.r.takeStruct(RgbChunk, .little) catch return null;
                    return .{ .rgb = rgb };
                },
                RgbaChunk.Tag => {
                    const rgba = self.r.takeStruct(RgbaChunk, .little) catch return null;
                    return .{ .rgba = rgba };
                },
                else => switch (two_bits) {
                    IndexChunk.Tag => {
                        const index: IndexChunk = @bitCast(first_byte);
                        std.debug.assert(index.index >= 0 and index.index <= 63);
                        self.r.toss(1);
                        return .{ .index = index };
                    },
                    DiffChunk.Tag => {
                        const diff: DiffChunk = @bitCast(first_byte);
                        self.r.toss(1);
                        return .{ .diff = diff };
                    },
                    LumaChunk.Tag => {
                        const luma = self.r.takeStruct(LumaChunk, .little) catch return null;
                        return .{ .luma = luma };
                    },
                    RunChunk.Tag => {
                        const run: RunChunk = @bitCast(first_byte);
                        std.debug.assert(run.getRun() >= 1 and run.getRun() <= 64);
                        self.r.toss(1);
                        return .{ .run = run };
                    },
                },
            }
        }
    };
};

test {
    _ = @import("Header.zig");
    _ = @import("Decoder.zig");
    _ = DiffChunk;
    _ = std.testing.refAllDecls(@This());
}
