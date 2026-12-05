const std = @import("std");
const Io = std.Io;
const qoi = @import("qoiz.zig");

const Header = @This();

magic: [4]u8 = "qoif".*,
/// image width in pixels (BE)
width: u32,
/// image height in pixels (BE)
height: u32,
channels: qoi.Channels,
colorspace: qoi.Colorspace,

pub const ParseError = Io.Reader.Error || error{
    BadHeader,
};

pub fn parse(r: *Io.Reader) ParseError!Header {
    var header: Header = undefined;
    header.magic = (try r.takeArray(4)).*;
    header.width = try r.takeInt(u32, .big);
    header.height = try r.takeInt(u32, .big);
    header.channels = r.takeEnum(qoi.Channels, .little) catch return error.BadHeader;
    header.colorspace = r.takeEnum(qoi.Colorspace, .little) catch return error.BadHeader;
    if (!std.mem.eql(u8, "qoif", &header.magic))
        return error.BadHeader;
    return header;
}

pub fn write(self: Header, w: *Io.Writer) Io.Writer.Error!void {
    try w.writeAll("qoif");
    try w.writeInt(u32, self.width, .big);
    try w.writeInt(u32, self.height, .big);
    try w.writeByte(@backingInt(self.channels));
    try w.writeByte(@backingInt(self.colorspace));
}

pub fn format(self: Header, out: *Io.Writer) Io.Writer.Error!void {
    return out.print("Dimensions: {d}x{d}px | Channels: {t} | Colorspace: {t}", .{
        self.width,
        self.height,
        self.channels,
        self.colorspace,
    });
}

test "parse and write Header" {
    const io = std.testing.io;
    const file = try Io.Dir.cwd().openFile(io, "./test_images/qoi_logo.qoi", .{});
    defer file.close(io);

    var read_buf: [2048]u8 = undefined;
    var file_reader = file.reader(io, &read_buf);
    const header: Header = try .parse(&file_reader.interface);

    var header_buf: [124]u8 = undefined;
    var fw: Io.Writer = .fixed(&header_buf);
    var fr: Io.Reader = .fixed(&header_buf);
    try header.write(&fw);
    const new: Header = try .parse(&fr);
    try std.testing.expectEqualDeep(header, new); // roundtrip
}
