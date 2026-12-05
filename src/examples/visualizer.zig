const std = @import("std");
const qoi = @import("qoi");
const rl = @import("raylib");

const Io = std.Io;

fn outputPpm(io: Io, image: qoi.Image) !void { // ppm format
    if (image.format != .rgb) return error.FormatUnsupported;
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

/// User raylib for rendering the image
fn renderImage(image: qoi.Image) !void {
    rl.setConfigFlags(.{ .window_resizable = true, .msaa_4x_hint = true });
    rl.setTargetFPS(60);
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
    const img_texture: rl.Texture = try .fromImage(img);
    defer img_texture.unload();

    var rotation: f32 = 0;
    var zoom: f32 = 0;

    while (!rl.windowShouldClose()) {
        // Input variables
        const screen_height: f32 = @floatFromInt(rl.getScreenHeight());
        const screen_width: f32 = @floatFromInt(rl.getScreenWidth());
        const image_width: f32 = @floatFromInt(image.width);
        const image_height: f32 = @floatFromInt(image.height);
        const mouse_pos: rl.Vector2 = rl.getMousePosition();
        const wheel = rl.getMouseWheelMove();
        const frame_time = rl.getFrameTime();

        _ = mouse_pos;

        // zoom
        zoom += wheel * 30;
        // std.log.debug("wheel: {d}, zoom: {d}", .{ wheel, zoom });

        // rotation
        if (rl.isKeyDown(.space)) {
            rotation += frame_time * 30;
        }
        if (rl.isKeyDown(.r) and rl.isKeyDown(.left_shift)) {
            rotation = 0;
        } else if (rl.isKeyPressed(.r)) {
            rotation += 90;
        }
        rotation = @mod(rotation, 360);
        // std.log.debug("rotation: {d}", .{rotation});

        // always show the full image
        const src_rec: rl.Rectangle = .init(0, 0, image_width, image_height);

        // maximize in the given space
        const h_ratio = screen_width / image_width;
        const v_ratio = screen_height / image_height;
        const ratio = @min(h_ratio, v_ratio);
        const dest_rec: rl.Rectangle = .init(
            screen_width / 2,
            screen_height / 2,
            image_width * ratio,
            image_height * ratio,
        );

        // this will be subtracted to dest_rec.{x,y}
        // so that is centered no matter what
        const origin: rl.Vector2 = .{
            .x = dest_rec.width / 2,
            .y = dest_rec.height / 2,
        };

        // ---- Drawing ----
        rl.beginDrawing();
        defer rl.endDrawing();

        rl.clearBackground(.black);
        rl.drawTexturePro(
            img_texture,
            src_rec,
            dest_rec,
            origin,
            rotation,
            .white,
        );
    }
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;
    var args = init.minimal.args.iterate();
    const prog = args.next().?;

    const directory = args.next() orelse {
        std.process.fatal("usage: {s} <directory>", .{prog});
    };

    const images = try qoi.loadImagesFromDir(io, gpa, directory, .rgba) orelse return;
    defer {
        for (images) |*image| image.deinit(gpa);
        gpa.free(images);
    }

    var rng_buf: [1]u8 = undefined;
    io.random(&rng_buf);
    const image = images[@as(usize, @intCast(rng_buf[0])) % images.len];

    std.log.info("Decoded image: {d}x{d}px | {B}", .{
        image.width,
        image.height,
        image.pixels.len,
    });

    // raylib loop
    try renderImage(image);
}
