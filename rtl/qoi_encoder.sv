// QOI encoder for fixed-size images (default 30x40), RGBA input.
// Pixel format: {R,G,B,A} = pixel_in[31:24], [23:16], [15:8], [7:0].
// Output is stored in out_mem with size out_size.

module qoi_encoder #(
    parameter int WIDTH = 30,
    parameter int HEIGHT = 40,
    parameter int OUT_ADDR_W = $clog2(14 + (WIDTH * HEIGHT * 5) + 8)
) (
    input  logic                  clk,
    input  logic                  rst_n,
    input  logic                  start,
    input  logic [31:0]           pixel_in,
    input  logic                  pixel_valid,
    output logic                  pixel_ready,
    output logic                  done,
    output logic [15:0]           out_size,
    input  logic [OUT_ADDR_W-1:0] out_rd_addr,
    output logic [7:0]            out_rd_data
);
    localparam int MAX_PIXELS = WIDTH * HEIGHT;
    localparam int MAX_OUT = 14 + (MAX_PIXELS * 5) + 8;
    localparam int PIXEL_COUNT_W = $clog2(MAX_PIXELS + 1);

    localparam logic [31:0] WIDTH_U  = WIDTH;
    localparam logic [31:0] HEIGHT_U = HEIGHT;

    typedef enum logic [1:0] {
        S_IDLE  = 2'd0,
        S_RUN   = 2'd1,
        S_FLUSH = 2'd2,
        S_DONE  = 2'd3
    } state_t;

    state_t state;

    logic [7:0] out_mem [0:MAX_OUT-1];
    logic [31:0] index [0:63];

    logic [31:0] prev_px;
    logic [5:0] run;
    logic [PIXEL_COUNT_W-1:0] pixel_count;
    logic [15:0] out_ptr;

    assign out_rd_data = out_mem[out_rd_addr];
    assign pixel_ready = (state == S_RUN) && (int'(pixel_count) < MAX_PIXELS);

    integer i;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            done <= 1'b0;
            out_size <= 16'd0;
            out_ptr <= 16'd0;
            pixel_count <= '0;
            prev_px <= 32'h000000ff;
            run <= 6'd0;
            for (i = 0; i < 64; i = i + 1) begin
                index[i] <= 32'h00000000;
            end
        end else begin
            case (state)
                S_IDLE: begin
                    done <= 1'b0;
                    if (start) begin
                        // Write QOI header.
                        out_mem[0]  <= 8'h71; // 'q'
                        out_mem[1]  <= 8'h6f; // 'o'
                        out_mem[2]  <= 8'h69; // 'i'
                        out_mem[3]  <= 8'h66; // 'f'
                        out_mem[4]  <= WIDTH_U[31:24];
                        out_mem[5]  <= WIDTH_U[23:16];
                        out_mem[6]  <= WIDTH_U[15:8];
                        out_mem[7]  <= WIDTH_U[7:0];
                        out_mem[8]  <= HEIGHT_U[31:24];
                        out_mem[9]  <= HEIGHT_U[23:16];
                        out_mem[10] <= HEIGHT_U[15:8];
                        out_mem[11] <= HEIGHT_U[7:0];
                        out_mem[12] <= 8'h04; // RGBA
                        out_mem[13] <= 8'h00; // colorspace

                        out_ptr <= 16'd14;
                        out_size <= 16'd0;
                        pixel_count <= '0;
                        prev_px <= 32'h000000ff;
                        run <= 6'd0;
                        for (i = 0; i < 64; i = i + 1) begin
                            index[i] <= 32'h00000000;
                        end
                        state <= S_RUN;
                    end
                end

                S_RUN: begin
                    done <= 1'b0;
                    if (pixel_valid && pixel_ready) begin
                        // Local temporaries for encoding.
                        int write_ptr;
                        int run_inc;
                        int hash;
                        logic [7:0] r, g, b, a;
                        logic [7:0] pr, pg, pb, pa;
                        int dr, dg, db;
                        int dr_dg, db_dg;
                        logic [5:0] index_pos;
                        logic [7:0] run_byte;
                        logic [7:0] diff_byte;
                        logic [7:0] luma_byte0;
                        logic [7:0] luma_byte1;
                        logic [1:0] dr2, dg2, db2;
                        logic [5:0] dg6;
                        logic [3:0] dr_dg4, db_dg4;

                        r = pixel_in[31:24];
                        g = pixel_in[23:16];
                        b = pixel_in[15:8];
                        a = pixel_in[7:0];

                        pr = prev_px[31:24];
                        pg = prev_px[23:16];
                        pb = prev_px[15:8];
                        pa = prev_px[7:0];

                        write_ptr = int'(out_ptr);

                        if (pixel_in == prev_px) begin
                            run_inc = int'(run) + 1;
                            if (run_inc == 62) begin
                                run_byte = 8'hc0 | {2'b00, (run_inc[5:0] - 6'd1)};
                                out_mem[write_ptr] <= run_byte;
                                write_ptr = write_ptr + 1;
                                run <= 6'd0;
                            end else begin
                                run <= run_inc[5:0];
                            end
                        end else begin
                            if (run > 0) begin
                                run_byte = 8'hc0 | {2'b00, (run - 6'd1)};
                                out_mem[write_ptr] <= run_byte;
                                write_ptr = write_ptr + 1;
                                run <= 6'd0;
                            end

                            hash = (r * 3) + (g * 5) + (b * 7) + (a * 11);
                            index_pos = hash[5:0];

                            if (index[index_pos] == pixel_in) begin
                                out_mem[write_ptr] <= {2'b00, index_pos};
                                write_ptr = write_ptr + 1;
                            end else begin
                                if (a == pa) begin
                                    dr = int'($signed({1'b0, r})) - int'($signed({1'b0, pr}));
                                    dg = int'($signed({1'b0, g})) - int'($signed({1'b0, pg}));
                                    db = int'($signed({1'b0, b})) - int'($signed({1'b0, pb}));

                                    if ((dr >= -2) && (dr <= 1) &&
                                        (dg >= -2) && (dg <= 1) &&
                                        (db >= -2) && (db <= 1)) begin
                                        dr2 = 2'(dr + 2);
                                        dg2 = 2'(dg + 2);
                                        db2 = 2'(db + 2);
                                        diff_byte = 8'h40 | {2'b00, dr2, dg2, db2};
                                        out_mem[write_ptr] <= diff_byte;
                                        write_ptr = write_ptr + 1;
                                    end else begin
                                        dr_dg = dr - dg;
                                        db_dg = db - dg;
                                        if ((dg >= -32) && (dg <= 31) &&
                                            (dr_dg >= -8) && (dr_dg <= 7) &&
                                            (db_dg >= -8) && (db_dg <= 7)) begin
                                            dg6 = 6'(dg + 32);
                                            dr_dg4 = 4'(dr_dg + 8);
                                            db_dg4 = 4'(db_dg + 8);
                                            luma_byte0 = 8'h80 | {2'b00, dg6};
                                            luma_byte1 = {dr_dg4, db_dg4};
                                            out_mem[write_ptr] <= luma_byte0;
                                            out_mem[write_ptr + 1] <= luma_byte1;
                                            write_ptr = write_ptr + 2;
                                        end else begin
                                            out_mem[write_ptr] <= 8'hfe;
                                            out_mem[write_ptr + 1] <= r;
                                            out_mem[write_ptr + 2] <= g;
                                            out_mem[write_ptr + 3] <= b;
                                            write_ptr = write_ptr + 4;
                                        end
                                    end
                                end else begin
                                    out_mem[write_ptr] <= 8'hff;
                                    out_mem[write_ptr + 1] <= r;
                                    out_mem[write_ptr + 2] <= g;
                                    out_mem[write_ptr + 3] <= b;
                                    out_mem[write_ptr + 4] <= a;
                                    write_ptr = write_ptr + 5;
                                end
                            end

                            index[index_pos] <= pixel_in;
                            prev_px <= pixel_in;
                        end

                        out_ptr <= write_ptr[15:0];
                        pixel_count <= pixel_count + 1'b1;

                        if (int'(pixel_count) + 1 == MAX_PIXELS) begin
                            state <= S_FLUSH;
                        end
                    end
                end

                S_FLUSH: begin
                    int write_ptr;
                    logic [7:0] run_byte;
                    write_ptr = int'(out_ptr);

                    if (run > 0) begin
                        run_byte = 8'hc0 | {2'b00, (run - 6'd1)};
                        out_mem[write_ptr] <= run_byte;
                        write_ptr = write_ptr + 1;
                        run <= 6'd0;
                    end

                    // 8-byte end marker.
                    out_mem[write_ptr + 0] <= 8'h00;
                    out_mem[write_ptr + 1] <= 8'h00;
                    out_mem[write_ptr + 2] <= 8'h00;
                    out_mem[write_ptr + 3] <= 8'h00;
                    out_mem[write_ptr + 4] <= 8'h00;
                    out_mem[write_ptr + 5] <= 8'h00;
                    out_mem[write_ptr + 6] <= 8'h00;
                    out_mem[write_ptr + 7] <= 8'h01;
                    write_ptr = write_ptr + 8;

                    out_ptr <= write_ptr[15:0];
                    out_size <= write_ptr[15:0];
                    done <= 1'b1;
                    state <= S_DONE;
                end

                S_DONE: begin
                    done <= 1'b1;
                    if (start) begin
                        // Restart encoding.
                        out_mem[0]  <= 8'h71; // 'q'
                        out_mem[1]  <= 8'h6f; // 'o'
                        out_mem[2]  <= 8'h69; // 'i'
                        out_mem[3]  <= 8'h66; // 'f'
                        out_mem[4]  <= WIDTH_U[31:24];
                        out_mem[5]  <= WIDTH_U[23:16];
                        out_mem[6]  <= WIDTH_U[15:8];
                        out_mem[7]  <= WIDTH_U[7:0];
                        out_mem[8]  <= HEIGHT_U[31:24];
                        out_mem[9]  <= HEIGHT_U[23:16];
                        out_mem[10] <= HEIGHT_U[15:8];
                        out_mem[11] <= HEIGHT_U[7:0];
                        out_mem[12] <= 8'h04; // RGBA
                        out_mem[13] <= 8'h00; // colorspace

                        out_ptr <= 16'd14;
                        out_size <= 16'd0;
                        pixel_count <= '0;
                        prev_px <= 32'h000000ff;
                        run <= 6'd0;
                        for (i = 0; i < 64; i = i + 1) begin
                            index[i] <= 32'h00000000;
                        end
                        state <= S_RUN;
                        done <= 1'b0;
                    end
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end
endmodule
