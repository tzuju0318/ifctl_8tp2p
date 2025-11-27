`timescale 1ns/1ps

module ifctl_8to2p_tb;

// ------------------------------------------------------------
// Clocks
// ------------------------------------------------------------
localparam CLKIN_PERIOD  = 13.468;  // 74.25 MHz
localparam VIPCLK_PERIOD = 3.367;   // 297 MHz

reg ClkIn   = 0;
reg VipClk  = 0;

always #(CLKIN_PERIOD/2)  ClkIn  = ~ClkIn;
always #(VIPCLK_PERIOD/2) VipClk = ~VipClk;

// ------------------------------------------------------------
// Reset
// ------------------------------------------------------------
reg Resetz = 0;
reg StmRst = 1;

initial begin
    Resetz = 0;
    StmRst = 1;
    #200;
    Resetz = 1;
    #200;
    StmRst = 0;
end

// ------------------------------------------------------------
// Video Timing Generator (4K@60 8 pixels/clk)
// Replace *ALL* your manual timing logic
// ------------------------------------------------------------

wire        vtg_De;
wire        vtg_Hs;
wire        vtg_Vs;

wire [9:0]  Data0, Data1, Data2, Data3, Data4, Data5, Data6, Data7;
wire [9:0]  R0, G0, B0;
wire [9:0]  R1, G1, B1;
wire [9:0]  R2, G2, B2;
wire [9:0]  R3, G3, B3;
wire [9:0]  R4, G4, B4;
wire [9:0]  R5, G5, B5;
wire [9:0]  R6, G6, B6;
wire [9:0]  R7, G7, B7;

video_timing_gen #(
    .HTotal        (550),     // 4400 / 8
    .H_front_porch (22),      // 176 / 8
    .H_back_porch  (37),      // 296 / 8
    .HSize         (480),     // 3840 / 8
    .HSynW         (11),      // 88 / 8

    .VTotal        (2250),
    .V_front_porch (8),
    .V_back_porch  (72),
    .VSize         (2160),
    .VSynW         (10),

    .PIXELS_PER_CYCLE(8)
) vtg (
    .rst_n       (Resetz),
    .vid_clk     (ClkIn),

    .DataEnable  (vtg_De),
    .Hsync       (vtg_Hs),
    .Vsync       (vtg_Vs),

    .Data0(Data0), .Data1(Data1), .Data2(Data2), .Data3(Data3),
    .Data4(Data4), .Data5(Data5), .Data6(Data6), .Data7(Data7),

    .R0(R0), .G0(G0), .B0(B0),
    .R1(R1), .G1(G1), .B1(B1),
    .R2(R2), .G2(G2), .B2(B2),
    .R3(R3), .G3(G3), .B3(B3),
    .R4(R4), .G4(G4), .B4(B4),
    .R5(R5), .G5(G5), .B5(B5),
    .R6(R6), .G6(G6), .B6(B6),
    .R7(R7), .G7(G7), .B7(B7),

    .pixel_pos0(), .pixel_pos1(), .pixel_pos2(), .pixel_pos3(),
    .pixel_pos4(), .pixel_pos5(), .pixel_pos6(), .pixel_pos7()
);

// ------------------------------------------------------------
// Convert VTG output â ifctl_8to2p input (240 bits)
// Pack each pixel into 30 bits (R[9:0],G[9:0],B[9:0])
// ------------------------------------------------------------
wire [29:0] P0 = {R0,G0,B0};
wire [29:0] P1 = {R1,G1,B1};
wire [29:0] P2 = {R2,G2,B2};
wire [29:0] P3 = {R3,G3,B3};
wire [29:0] P4 = {R4,G4,B4};
wire [29:0] P5 = {R5,G5,B5};
wire [29:0] P6 = {R6,G6,B6};
wire [29:0] P7 = {R7,G7,B7};

wire [239:0] PixIn = {P7,P6,P5,P4,P3,P2,P1,P0};

// ------------------------------------------------------------
// DUT instantiation
// ------------------------------------------------------------
wire HsOut, VsOut, DeOut, Valid;
wire [59:0] PixOut;

ifctl_8to2p dut (
    .Resetz (Resetz),
    .StmRst (StmRst),
    .YCbCr420In(1'b0),

    .ClkIn  (ClkIn),
    .HsIn   (vtg_Hs),
    .VsIn   (vtg_Vs),
    .DeIn   (vtg_De),

    .PixIn  (PixIn),
    .CkEn   (1'b1),

    .VipClk (VipClk),

    .HsOut  (HsOut),
    .VsOut  (VsOut),
    .DeOut  (DeOut),
    .PixOut (PixOut),
    .Valid  (Valid)
);

// ------------------------------------------------------------
// Output monitor
// ------------------------------------------------------------
integer op_cnt = 0;

always @(posedge VipClk) begin
    if (Valid && DeOut) begin
        op_cnt = op_cnt+1;
        if (op_cnt < 20)
            $display("[%0t] OUT Px = %h_%h  HS=%b VS=%b DE=%b",
                $time, PixOut[59:30], PixOut[29:0], HsOut, VsOut, DeOut);
    end
end

// ------------------------------------------------------------
// Dump waves
// ------------------------------------------------------------
initial begin
    $dumpfile("ifctl_8to2p_tb.vcd");
    $dumpvars(0, ifctl_8to2p_tb);
    #5000000;
    $finish;
end

endmodule