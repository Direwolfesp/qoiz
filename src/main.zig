const std = @import("std");
const qoi = @import("qoi");
const rl = @import("raylib");

const Io = std.Io;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;

    // decode image
    const filename = "./test_images/dice.qoi";
    var qoi_image = try qoi.loadImage(io, gpa, filename, .rgba);
    defer qoi_image.deinit(gpa);
    std.debug.print("Parsed {q}: {d}x{d}\n", .{ filename, qoi_image.width, qoi_image.height });

    // init raylib
    rl.setConfigFlags(.{ .window_resizable = true });
    rl.initWindow(1270, 720, "qoiz_image_viewer");
    defer rl.closeWindow();

    const img: rl.Image = .{
        .data = @ptrCast(@constCast(qoi_image.pixels.ptr)),
        .format = .uncompressed_r8g8b8a8,
        .height = @intCast(qoi_image.height),
        .width = @intCast(qoi_image.width),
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
