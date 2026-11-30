`timescale 1ns/1ps
module tb_fpga_uart_top;
    localparam integer UART_CLKS_PER_BIT = 4;
    localparam integer SAMPLE_WORDS = 3360;
    logic CLOCK_50 = 1'b0;
    logic [3:0] KEY = 4'b1110;
    logic UART_RXD = 1'b1;
    logic UART_TXD;
    logic [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5;
    logic [9:0] LEDR;
    logic [15:0] sample_mem [0:SAMPLE_WORDS-1];

    logic [7:0] response_byte;
    logic response_valid, response_frame_error, response_rx_busy;
    logic [7:0] response [0:11];
    integer response_count = 0;
    integer i;
    logic [15:0] request_crc;
    logic [15:0] response_crc;

    // MATLAB golden logits for sample 0 (same file tb_eeg_top uses).
    localparam integer OUTPUT_SIZE = 105;
    // The GRU uses finite LUTs, while MATLAB's golden uses continuous
    // sigmoid/tanh, so the winning logit is checked within this bound.
    localparam integer LOGIT_TOLERANCE = 512;
    logic signed [15:0] golden [0:OUTPUT_SIZE-1];
    integer expected_index;
    logic signed [15:0] expected_max;
    logic signed [15:0] response_logit;
    integer logit_diff;

    always #10 CLOCK_50 = ~CLOCK_50;

    fpga_uart_top #(
        .UART_CLKS_PER_BIT(UART_CLKS_PER_BIT),
        .USE_PLL(1'b0),
        .INPUT_EVEN_FILE("../mem/dsconv1_dsconv2/board/sample0_q12_even.mem"),
        .INPUT_ODD_FILE("../mem/dsconv1_dsconv2/board/sample0_q12_odd.mem"),
        .CONV1_DW_W_FILE("../mem/dsconv1_dsconv2/weights/conv1_depthwise_W_kh2.mem"),
        .CONV1_DW_B_FILE("../mem/dsconv1_dsconv2/weights/conv1_depthwise_b.mem"),
        .CONV1_PW_W_FILE("../mem/dsconv1_dsconv2/weights/conv1_pointwise_W_x3.mem"),
        .CONV1_PW_B_FILE("../mem/dsconv1_dsconv2/weights/conv1_pointwise_b_x3.mem"),
        .BN1_A_FILE("../mem/dsconv1_dsconv2/weights/bn1_A.mem"),
        .BN1_B_FILE("../mem/dsconv1_dsconv2/weights/bn1_B.mem"),
        .CONV2_DW_W_FILE("../mem/dsconv1_dsconv2/weights/conv2_depthwise_W_kh2.mem"),
        .CONV2_DW_B_FILE("../mem/dsconv1_dsconv2/weights/conv2_depthwise_b.mem"),
        .CONV2_PW_W_FILE("../mem/dsconv1_dsconv2/weights/conv2_pointwise_W_x5.mem"),
        .CONV2_PW_B_FILE("../mem/dsconv1_dsconv2/weights/conv2_pointwise_b_x5.mem"),
        .BN2_A_FILE("../mem/dsconv1_dsconv2/weights/bn2_A.mem"),
        .BN2_B_FILE("../mem/dsconv1_dsconv2/weights/bn2_B.mem"),
        .CONV3_W_FILE("../mem/dsconv1_dsconv2/weights/conv3_W.mem"),
        .CONV3_B_FILE("../mem/dsconv1_dsconv2/weights/conv3_b.mem"),
        .CONV3_PACKED_W_FILE("../mem/dsconv1_dsconv2/weights/conv3_W_x3.mem"),
        .CONV3_PACKED_B_FILE("../mem/dsconv1_dsconv2/weights/conv3_b_x3.mem"),
        .BN3_A_FILE("../mem/dsconv1_dsconv2/weights/bn3_A.mem"),
        .BN3_B_FILE("../mem/dsconv1_dsconv2/weights/bn3_B.mem"),
        .GRU_WR_FILE("../mem/dsconv1_dsconv2/weights/gru_Wr.mem"),
        .GRU_WZ_FILE("../mem/dsconv1_dsconv2/weights/gru_Wz.mem"),
        .GRU_WH_FILE("../mem/dsconv1_dsconv2/weights/gru_Wh.mem"),
        .GRU_UR_FILE("../mem/dsconv1_dsconv2/weights/gru_Ur.mem"),
        .GRU_UZ_FILE("../mem/dsconv1_dsconv2/weights/gru_Uz.mem"),
        .GRU_UH_FILE("../mem/dsconv1_dsconv2/weights/gru_Uh.mem"),
        .GRU_BR_FILE("../mem/dsconv1_dsconv2/weights/gru_br.mem"),
        .GRU_BZ_FILE("../mem/dsconv1_dsconv2/weights/gru_bz.mem"),
        .GRU_BH_FILE("../mem/dsconv1_dsconv2/weights/gru_bh.mem"),
        .ACTIVATION_LUT_FILE("../mem/lut/gru_activation_lut_q15.mem"),
        .FC1_W_FILE("../mem/dsconv1_dsconv2/weights/fc_1_W.mem"),
        .FC1_B_FILE("../mem/dsconv1_dsconv2/weights/fc_1_b.mem"),
        .FC_BN_A_FILE("../mem/dsconv1_dsconv2/weights/bn_2_A.mem"),
        .FC_BN_B_FILE("../mem/dsconv1_dsconv2/weights/bn_2_B.mem"),
        .FC_OUT_W_FILE("../mem/dsconv1_dsconv2/weights/fc_out_W.mem"),
        .FC_OUT_B_FILE("../mem/dsconv1_dsconv2/weights/fc_out_b.mem")
    ) dut (
        .CLOCK_50(CLOCK_50), .KEY(KEY),
        .UART_RXD(UART_RXD), .UART_TXD(UART_TXD),
        .HEX0(HEX0), .HEX1(HEX1), .HEX2(HEX2),
        .HEX3(HEX3), .HEX4(HEX4), .HEX5(HEX5), .LEDR(LEDR)
    );

    // Decode the FPGA response using the same physical UART timing.
    uart_rx #(.CLKS_PER_BIT(UART_CLKS_PER_BIT)) response_decoder (
        .clk(CLOCK_50), .rst_n(KEY[0]), .serial_rx(UART_TXD),
        .data(response_byte), .valid(response_valid),
        .framing_error(response_frame_error), .busy(response_rx_busy)
    );

    always @(posedge CLOCK_50) begin
        if (response_valid) begin
            response[response_count] <= response_byte;
            response_count <= response_count + 1;
        end
        if (response_frame_error)
            $fatal(1, "FPGA UART response framing error");
    end

    function automatic logic [15:0] crc_next(
        input logic [15:0] current_crc,
        input logic [7:0] value
    );
        logic [15:0] crc;
        integer bit_index;
        begin
            crc = current_crc;
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                if (crc[15] ^ value[7-bit_index])
                    crc = {crc[14:0],1'b0} ^ 16'h1021;
                else
                    crc = {crc[14:0],1'b0};
            end
            crc_next = crc;
        end
    endfunction

    task automatic uart_send_byte(input logic [7:0] value);
        integer bit_index;
        begin
            UART_RXD = 1'b0;
            repeat (UART_CLKS_PER_BIT) @(posedge CLOCK_50);
            for (bit_index = 0; bit_index < 8; bit_index = bit_index + 1) begin
                UART_RXD = value[bit_index];
                repeat (UART_CLKS_PER_BIT) @(posedge CLOCK_50);
            end
            UART_RXD = 1'b1;
            repeat (UART_CLKS_PER_BIT) @(posedge CLOCK_50);
        end
    endtask

    task automatic send_body_byte(input logic [7:0] value);
        begin
            uart_send_byte(value);
            request_crc = crc_next(request_crc, value);
        end
    endtask

    initial begin
        $readmemh("../mem/board/sample0_q12.mem", sample_mem);
        $readmemh("../mem/dsconv1_dsconv2/golden/q_fc_out_act_sample0.mem",
                  golden);
        expected_index = 0;
        expected_max = golden[0];
        for (i = 1; i < OUTPUT_SIZE; i = i + 1) begin
            if ($signed(golden[i]) > $signed(expected_max)) begin
                expected_max = golden[i];
                expected_index = i;
            end
        end
        repeat (10) @(posedge CLOCK_50);
        KEY[0] = 1'b1;
        repeat (10) @(posedge CLOCK_50);

        request_crc = 16'hFFFF;
        uart_send_byte(8'hA5);
        uart_send_byte(8'h5A);
        send_body_byte(8'h78);
        send_body_byte(8'h56);
        send_body_byte(8'h34);
        send_body_byte(8'h12);
        send_body_byte(8'h20); // 3360 = 0x0D20
        send_body_byte(8'h0D);
        for (i = 0; i < SAMPLE_WORDS; i = i + 1) begin
            send_body_byte(sample_mem[i][7:0]);
            send_body_byte(sample_mem[i][15:8]);
        end
        uart_send_byte(request_crc[7:0]);
        uart_send_byte(request_crc[15:8]);

        fork
            begin
                wait(response_count == 12);
            end
            begin
                #400000000;
                $fatal(1, "Timed out waiting for complete FPGA response");
            end
        join_any
        disable fork;
        repeat (5) @(posedge CLOCK_50);

        if ((response[0] !== 8'h5A) || (response[1] !== 8'hA5))
            $fatal(1, "Response magic mismatch");
        if ({response[5],response[4],response[3],response[2]} !== 32'h12345678)
            $fatal(1, "Response sample ID mismatch");
        if (response[6] !== 8'd0)
            $fatal(1, "FPGA returned status %0d", response[6]);
        // Class must match the MATLAB golden argmax exactly.
        if (response[7] !== expected_index[7:0])
            $fatal(1, "Expected class %0d, received %0d",
                   expected_index, response[7]);
        // UART must deliver exactly the logit the inference core produced.
        response_logit = $signed({response[9],response[8]});
        if (response_logit !== dut.core_winning_logit)
            $fatal(1, "UART logit %0d differs from core logit %0d",
                   response_logit, dut.core_winning_logit);
        // Fixed-point LUT GRU vs. MATLAB float: same bound as tb_eeg_top.
        logit_diff = response_logit - expected_max;
        if (logit_diff < 0)
            logit_diff = -logit_diff;
        if (logit_diff > LOGIT_TOLERANCE)
            $fatal(1, "Winning logit %0d is %0d away from MATLAB %0d (limit %0d)",
                   response_logit, logit_diff, expected_max, LOGIT_TOLERANCE);

        response_crc = 16'hFFFF;
        for (i = 2; i <= 9; i = i + 1)
            response_crc = crc_next(response_crc, response[i]);
        if ({response[11],response[10]} !== response_crc)
            $fatal(1, "Response CRC mismatch");
        if ((dut.subject_id !== 7'd1) ||
            (HEX3 !== 7'b0010010) ||
            (HEX2 !== 7'b1000000) ||
            (HEX1 !== 7'b1000000) ||
            (HEX0 !== 7'b1111001))
            $fatal(1, "Seven-segment display does not show subject S001");

        $display("PASS: UART inference returned sample=%08h class=%0d subject=S%03d logit=%0d CRC=%04h.",
                 {response[5],response[4],response[3],response[2]},
                 response[7], dut.subject_id,
                 $signed({response[9],response[8]}), response_crc);
        $finish;
    end
endmodule
