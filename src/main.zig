const std = @import("std");
const qoi = @import("qoi");
const rl = @import("raylib");

const Io = std.Io;

fn outputPpm(io: Io, image: qoi.Image) !void { // ppm format
    const ppm_file = try Io.Dir.cwd().createFile(io, "./output.ppm", .{});
    defer ppm_file.close(io);
    var wr_buf: [4096]u8 = undefined;
    var wr = ppm_file.writer(io, &wr_buf);

    try wr.interface.writeAll("P3\n");
    try wr.interface.print("{d} {d}\n", .{ image.width, image.height });
    try wr.interface.writeAll("255\n");
    var window = std.mem.window(u8, image.pixels, 3, 3);
    while (window.next()) |rgb| {
        try wr.interface.print("{d} {d} {d}\n", .{ rgb[0], rgb[1], rgb[2] });
    }
    try wr.flush();
}

fn outputRaylib(image: qoi.Image) !void {
    rl.setConfigFlags(.{ .window_resizable = true, .msaa_4x_hint = true });
    rl.initWindow(1270, 720, "qoiz_image_viewer");
    defer rl.closeWindow();

    const img: rl.Image = .{
        .data = @ptrCast(@constCast(image.pixels.ptr)),
        .format = switch (image.format) {
            .grayscale => .uncompressed_grayscale,
            .rgb => .uncompressed_r8g8b8,
            .rgba => .uncompressed_r8g8b8a8,
        },
        .height = @intCast(image.height),
        .width = @intCast(image.width),
        .mipmaps = 1,
    };
    const img_texture = try rl.Texture.fromImage(img);
    defer img_texture.unload();

    while (!rl.windowShouldClose()) {
        rl.beginDrawing();
        defer rl.endDrawing();

        rl.clearBackground(.black);
        rl.drawTexture(img_texture, 0, 0, .white);
    }
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;

    // decode image
    // const filename = "./test_images/dice.qoi";
    const filename = "./test_images/wikipedia_008.qoi";
    // const filename = "./test_images/kodim10.qoi";
    // const filename = "./test_images/kodim23.qoi";
    // const filename = "./test_images/qoi_logo.qoi";
    // const filename = "./test_images/testcard.qoi";
    // const filename = "./test_images/testcard_rgba.qoi";
    var image = try qoi.loadImage(io, gpa, filename, .rgb);
    defer image.deinit(gpa);
    std.log.info("Decoded {q}: {d}x{d}px | {B}", .{
        filename,
        image.width,
        image.height,
        image.pixels.len,
    });
    try outputRaylib(image);
}
