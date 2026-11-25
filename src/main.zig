const std = @import("std");
const qoi = @import("qoi");
const Io = std.Io;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const file = try Io.Dir.cwd().openFile(io, "./test_images/kodim23.qoi", .{});
    defer file.close(io);

    var read_buf: [2048]u8 = undefined;
    var file_reader = file.reader(io, &read_buf);

    var aw: Io.Writer.Allocating = .init(init.gpa);
    defer aw.deinit();

    var dec: qoi.Decoder = .init(&file_reader.interface);
    try dec.decode(&aw.writer, .{ .output_format = .rgb });
}
