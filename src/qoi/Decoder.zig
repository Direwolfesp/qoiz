const std = @import("std");
const qoi = @import("qoi.zig");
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
seen_pixels: [64]Pixel = @splat(.default),
/// Last seen pixel hash, needed because its not possible to index
/// last pixel trivialy.
last_hash: ?usize = null,
/// Source of encoded chunks
reader: *Io.Reader,
chunk_iter: qoi.Chunk.Iterator,

pub fn init(r: *Io.Reader) Decoder {
    return .{ .reader = r, .chunk_iter = .init(r) };
}

/// The decoded output desired pixel format
pub const OutputFormat = enum {
    rgba,
    rgb,
    grayscale,
};

const DecodeOptions = struct {
    output_format: OutputFormat = .rgb,
};

fn lastPixel(self: *Decoder) Pixel {
    return self.seen_pixels[self.seen_pixels.len - 1];
}

fn nextPixel(self: *Decoder) ?Pixel {
    if (self.left == 0) return null;
    if (self.repeat != 0) {
        self.repeat -= 1;
        return self.seen_pixels[self.seen_pixels.len - 1];
    }

    const chunk = self.chunk_iter.next() orelse return null;
    const pixel: Pixel = switch (chunk) {
        .rgb => |rgb| .fromRgb(rgb.red, rgb.green, rgb.blue),
        .rgba => |rgba| .fromRgba(rgba.red, rgba.green, rgba.blue, rgba.alpha),
        .index => |index_chunk| self.seen_pixels[index_chunk.index],
        .diff => |diff| blk: {
            var last_pixel = self.seen_pixels[self.seen_pixels.len - 1];
            last_pixel.red +%= diff.redDiff();
            last_pixel.green +%= diff.greenDiff();
            last_pixel.blue +%= diff.blueDiff();
            break :blk last_pixel;
        },
        .luma => |luma| blk: {
            var last_pixel = self.seen_pixels[self.seen_pixels.len - 1];
            last_pixel.red +%= luma.redDiff();
            last_pixel.green +%= luma.greenDiff();
            last_pixel.blue +%= luma.blueDiff();
            break :blk last_pixel;
        },
        .run => |run| blk: {
            const repeat = run.getRun();
            const last_pixel = self.seen_pixels[self.seen_pixels.len - 1];
            break :blk last_pixel;
        },
    };

    return pixel;
}

pub fn decode(self: *Decoder, out: *Io.Writer, options: DecodeOptions) !void {
    const header: Header = try .parse(self.reader);
    self.left = header.height * header.width;

    var i: u64 = 0;
    var iter: qoi.Chunk.Iterator = .init(self.reader);
    while (iter.next()) |chunk| {
        if (i >= num_pixels) break;
        switch (options.output_format) {
            .rgb => try out.writeAll(&[3]u8{ pixel.red, pixel.green, pixel.blue }),
            .rgba => try out.writeAll(&[3]u8{ pixel.red, pixel.green, pixel.blue, pixel.alpha }),
            .grayscale => try out.writeByte(pixel.toGrayScale()),
        }
        self.seen_pixels[pixel.indexPosition()] = pixel;
        i += 1;
    }
}

/// Internal pixel representation layout.
/// Might not match output format.
const Pixel = struct {
    red: u8,
    green: u8,
    blue: u8,
    alpha: u8,

    pub const default: Pixel = .{
        .red = 0,
        .green = 0,
        .blue = 0,
        .alpha = 255,
    };

    fn indexPosition(self: Pixel) usize {
        return (self.red * 3 + self.green * 5 + self.blue * 7 + self.alpha * 11) % 64;
    }

    fn toGrayScale(self: Pixel) u8 {
        return self.red * 0.3 + self.green * 0.59 + self.blue * 0.11;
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
