const std = @import("std");
const qoi = @import("qoiz.zig");
const Header = @import("Header.zig");
const Io = std.Io;

const Decoder = @This();

/// Pixels left to decode from the image. Note that this might
/// be more than the number of chunks.
left: u64 = 0,
/// Private: used to track Run-Length pixels
repeat: u64 = 0,
/// An array of previously seen pixel values. Their position
/// is calculated by a hash function of the color value.
seen_pixels: [64]Pixel = @splat(.transparent),
/// Last seen pixel hash, needed because its not possible to index
/// last pixel trivialy.
last_hash: ?usize = null,
/// Source of encoded chunks
reader: *Io.Reader,
chunk_iter: qoi.Chunk.Iterator,
/// Error information available when decoding failed
error_msg: ?[]const u8 = null,

pub fn init(r: *Io.Reader) Decoder {
    return .{ .reader = r, .chunk_iter = .init(r) };
}

/// The decoded output desired pixel format
pub const OutputFormat = enum {
    rgba,
    rgb,
    grayscale,
    ppm,
};

/// Returns the last seen pixel or the `Pixel.default` if
/// no previously seen one.
fn lastPixel(self: *Decoder) Pixel {
    return self.seen_pixels[self.last_hash orelse return .default];
}

/// Marks the pixel as the lastly consumed pixel.
fn registerPixel(self: *Decoder, p: Pixel) void {
    const hash = p.hash();
    self.last_hash = hash;
    self.seen_pixels[hash] = p;
}

/// This function shall provide a new pixel until we
/// completed the entire image.
///
/// Note that this function works on a higher level than
/// Chunk data, as there might be much less chunks that
/// actual pixels due to compression.
fn nextPixel(self: *Decoder) ?Pixel {
    // we finished decoding pixels
    if (self.left == 0) return null;

    // Run case: consume the last seen pixel again.
    // No need to register it.
    if (self.repeat > 0) {
        self.repeat -= 1;
        self.left -= 1;
        return self.lastPixel();
    }

    // Otherwise ask for a new chunk and process it
    const chunk = self.chunk_iter.next() orelse return null;

    const pixel: Pixel = switch (chunk) {
        .rgb => |rgb| .fromRgb(rgb.red, rgb.green, rgb.blue),
        .rgba => |rgba| .fromRgba(rgba.red, rgba.green, rgba.blue, rgba.alpha),
        .index => |index_chunk| self.seen_pixels[index_chunk.index],
        .diff => |diff| blk: {
            var last_pixel = self.lastPixel();
            last_pixel.red +%= diff.redDiff();
            last_pixel.green +%= diff.greenDiff();
            last_pixel.blue +%= diff.blueDiff();
            break :blk last_pixel;
        },
        .luma => |luma| blk: {
            var last_pixel = self.lastPixel();
            last_pixel.red +%= luma.redDiff();
            last_pixel.green +%= luma.greenDiff();
            last_pixel.blue +%= luma.blueDiff();
            break :blk last_pixel;
        },
        .run => |run_chunk| blk: {
            self.repeat = run_chunk.getRun();
            self.repeat -= 1;
            break :blk self.lastPixel();
        },
    };

    self.registerPixel(pixel);
    self.left -= 1;
    return pixel;
}

pub const Error = Io.Writer.Error || Io.Reader.Error || error{
    DecodeFailure,
};

pub const DecodeOptions = struct {
    output_format: OutputFormat = .rgb,
};

pub const ImageInfo = struct {
    width: u32,
    height: u32,
};

/// Dumps all the pixels data to the destination `out` using the desired format in `options`
pub fn decode(self: *Decoder, out: *Io.Writer, options: DecodeOptions) Error!ImageInfo {
    const header = Header.parse(self.reader) catch |err| switch (err) {
        error.BadHeader => {
            self.error_msg = "Not a QOI image";
            return error.DecodeFailure;
        },
        else => |e| {
            self.error_msg = "I/O Error";
            return e;
        },
    };

    self.left = header.height * header.width;

    switch (options.output_format) {
        .rgb => try self.outputRgb(out),
        .rgba => try self.outputRgba(out),
        .grayscale => try self.outputGrayScale(out),
        .ppm => try self.outputPpm(out, header.width, header.height),
    }

    if (self.left != 0) {
        self.error_msg = "Partial decoding";
        return error.DecodeFailure;
    }

    return .{
        .width = header.width,
        .height = header.height,
    };
}

fn outputGrayScale(self: *Decoder, out: *Io.Writer) !void {
    while (self.nextPixel()) |pixel| {
        try out.writeByte(pixel.toGrayScale());
    }
}

fn outputRgba(self: *Decoder, out: *Io.Writer) !void {
    while (self.nextPixel()) |pixel| {
        try out.writeAll(&[4]u8{
            pixel.red,
            pixel.green,
            pixel.blue,
            pixel.alpha,
        });
    }
}

fn outputRgb(self: *Decoder, out: *Io.Writer) !void {
    while (self.nextPixel()) |pixel| {
        try out.writeAll(&[3]u8{
            pixel.red,
            pixel.green,
            pixel.blue,
        });
    }
}

fn outputPpm(self: *Decoder, out: *Io.Writer, width: u32, height: u32) !void {
    try out.writeAll("P3\n");
    try out.print("{d} {d}\n", .{ width, height });
    try out.writeAll("255\n");
    while (self.nextPixel()) |pixel| {
        try out.print("{d} {d} {d}\n", .{
            pixel.red,
            pixel.green,
            pixel.blue,
        });
    }
}

/// Internal pixel representation layout used
/// for applying common transformations
const Pixel = struct {
    red: u8 = 0,
    green: u8 = 0,
    blue: u8 = 0,
    alpha: u8 = 255,

    pub const default: Pixel = .{};

    pub const transparent: Pixel = .{ .alpha = 0 };

    /// Used to calculate the pixel index
    /// into the Decoder internal array[64] of seen pixels.
    pub fn hash(self: Pixel) usize {
        return (@as(u32, self.red) * 3 +
            @as(u32, self.green) * 5 +
            @as(u32, self.blue) * 7 +
            @as(u32, self.alpha) * 11) % 64;
    }

    pub fn toGrayScale(self: Pixel) u8 {
        const gray =
            @as(f32, @floatFromInt(self.red)) * 0.3 +
            @as(f32, @floatFromInt(self.green)) * 0.59 +
            @as(f32, @floatFromInt(self.blue)) * 0.11;
        return @intFromFloat(gray);
    }

    pub fn fromRgb(red: u8, green: u8, blue: u8) Pixel {
        return .{
            .red = red,
            .green = green,
            .blue = blue,
            .alpha = 255,
        };
    }

    pub fn fromRgba(red: u8, green: u8, blue: u8, alpha: u8) Pixel {
        return .{
            .red = red,
            .green = green,
            .blue = blue,
            .alpha = alpha,
        };
    }
};
