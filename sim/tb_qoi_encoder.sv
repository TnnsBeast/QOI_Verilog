`timescale 1ns/1ps

module tb_qoi_encoder;
    localparam int WIDTH = 30;
    localparam int HEIGHT = 40;
    localparam int MAX_PIXELS = WIDTH * HEIGHT;
    localparam int MAX_OUT = 14 + (MAX_PIXELS * 5) + 8;
    localparam int OUT_ADDR_W = $clog2(MAX_OUT);

    logic clk;
    logic rst_n;
    logic start;
    logic [31:0] pixel_in;
    logic pixel_valid;
    logic pixel_ready;
    logic done;
    logic [15:0] out_size;
    logic [OUT_ADDR_W-1:0] out_rd_addr;
    logic [7:0] out_rd_data;

    logic [31:0] img [0:MAX_PIXELS-1];

    qoi_encoder #(
        .WIDTH(WIDTH),
        .HEIGHT(HEIGHT),
        .OUT_ADDR_W(OUT_ADDR_W)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .pixel_in(pixel_in),
        .pixel_valid(pixel_valid),
        .pixel_ready(pixel_ready),
        .done(done),
        .out_size(out_size),
        .out_rd_addr(out_rd_addr),
        .out_rd_data(out_rd_data)
    );

    // Clock generation.
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic write_rgba_file(input string path);
        int fd;
        int i;

        fd = $fopen(path, "wb");
        if (fd == 0) begin
            $display("ERROR: failed to open %s", path);
        end else begin
            for (i = 0; i < MAX_PIXELS; i = i + 1) begin
                $fwrite(fd, "%c", img[i][31:24]);
                $fwrite(fd, "%c", img[i][23:16]);
                $fwrite(fd, "%c", img[i][15:8]);
                $fwrite(fd, "%c", img[i][7:0]);
            end
            $fclose(fd);
        end
    endtask

    task automatic write_qoi_file(input string path);
        int fd;
        int i;

        fd = $fopen(path, "wb");
        if (fd == 0) begin
            $display("ERROR: failed to open %s", path);
        end else begin
            for (i = 0; i < out_size; i = i + 1) begin
                out_rd_addr = i[OUT_ADDR_W-1:0];
                #1;
                $fwrite(fd, "%c", out_rd_data);
            end
            $fclose(fd);
            $display("Wrote %s with %0d bytes", path, out_size);
        end
    endtask

    task automatic drive_encode;
        int i;

        start = 1'b1;
        @(posedge clk);
        start = 1'b0;

        i = 0;
        while (i < MAX_PIXELS) begin
            if (pixel_ready) begin
                pixel_in = img[i];
                pixel_valid = 1'b1;
                @(posedge clk);
                pixel_valid = 1'b0;
                i = i + 1;
            end else begin
                @(posedge clk);
            end
        end

        wait (done);
        @(posedge clk);
    endtask

    task automatic reset_dut;
        rst_n = 1'b0;
        start = 1'b0;
        pixel_in = 32'h0;
        pixel_valid = 1'b0;
        out_rd_addr = '0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
    endtask

    task automatic make_random;
        int i;
        logic [7:0] r;
        logic [7:0] g;
        logic [7:0] b;

        for (i = 0; i < MAX_PIXELS; i = i + 1) begin
            r = $urandom()[7:0];
            g = $urandom()[7:0];
            b = $urandom()[7:0];
            img[i] = {r, g, b, 8'hff};
        end
    endtask

    task automatic make_smiley;
        int i;
        int x;
        int y;
        int dx;
        int dy;
        int dist2;
        int ex;
        int ey;
        int md2;
        int cx;
        int cy;
        int r_face;
        int r_eye;
        int r_mouth;
        int mouth_th;
        int mouth_cy;
        logic [31:0] px;

        cx = (WIDTH / 2) - 1;
        cy = (HEIGHT / 2) - 2;
        r_face = 12;
        r_eye = 2;
        r_mouth = 6;
        mouth_th = 2;
        mouth_cy = cy + 6;

        for (i = 0; i < MAX_PIXELS; i = i + 1) begin
            x = i % WIDTH;
            y = i / WIDTH;
            px = 32'h000000ff;

            dx = x - cx;
            dy = y - cy;
            dist2 = dx * dx + dy * dy;
            if (dist2 <= (r_face * r_face)) begin
                px = 32'h00ff00ff;
            end

            ex = x - (cx - 4);
            ey = y - (cy - 4);
            if ((ex * ex + ey * ey) <= (r_eye * r_eye)) begin
                px = 32'h000000ff;
            end
            ex = x - (cx + 4);
            ey = y - (cy - 4);
            if ((ex * ex + ey * ey) <= (r_eye * r_eye)) begin
                px = 32'h000000ff;
            end

            ex = x - cx;
            ey = y - mouth_cy;
            md2 = ex * ex + ey * ey;
            if ((ey >= 0) &&
                (md2 <= (r_mouth * r_mouth)) &&
                (md2 >= ((r_mouth - mouth_th) * (r_mouth - mouth_th)))) begin
                px = 32'h000000ff;
            end

            img[i] = px;
        end
    endtask

    initial begin
        int unsigned seed;

        seed = 32'h1a2b3c4d;
        void'($urandom(seed));

        reset_dut();
        make_random();
        write_rgba_file("assets/rgba/random_image.rgba");
        drive_encode();
        write_qoi_file("assets/qoi/random.qoi");

        reset_dut();
        make_smiley();
        write_rgba_file("assets/rgba/smiley_image.rgba");
        drive_encode();
        write_qoi_file("assets/qoi/smiley.qoi");

        $finish;
    end
endmodule
