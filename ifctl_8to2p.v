/*	
 *	File:		ifctl_8to2p.v
 *	Description:	Input FIFO control - 8 pixels/clock to 2 pixels/clock conversion
 *	Author:		Modified from ifctl_8p.v
 *	Date:		2025/11/27
 *	
 *	Specification:
 *	- Input:  8 pixels/clock @ 74.25 MHz (4K@60Hz) - 240 bits (8*30)
 *	- Output: 2 pixels/clock @ 297 MHz - 60 bits (2*30)
 *	- Input holds for 4 cycles to complete output
 */
module	ifctl_8to2p(
	Resetz,		StmRst,		YCbCr420In,
	ClkIn,		HsIn,		VsIn,		DeIn,		PixIn,
	CkEn,
	VipClk,		HsOut,		VsOut,		DeOut,		PixOut,
	Valid
	);

localparam	FIFO_LEN	= 432; // For 8px to 2px conversion (8/2 = 4x deeper) 432

input		Resetz, StmRst;
input		YCbCr420In;
// from HDMI input
input		ClkIn, HsIn, VsIn, DeIn;
input		CkEn;
input	[239:0]	PixIn;		// 8 pixels * 30 bits
// to ProAV
input		VipClk;
output		HsOut, VsOut, DeOut;
output	[59:0]	PixOut;		// 2 pixels * 30 bits
output		Valid;

/************************************************
 *						*
 *		Input clock domain		*
 *		@ 74.25 MHz			*
 ************************************************/
reg	[8:0]	WrAdr;
wire		WrEnd	= ((WrAdr + 1) >= FIFO_LEN);
always	@(posedge ClkIn or negedge Resetz)
   if (!Resetz)		WrAdr	<= 0;
   else if (StmRst)	WrAdr	<= 0;
   else if (CkEn)
      if (WrEnd)	WrAdr	<= 0;
      else		WrAdr	<= WrAdr + 1;

reg		WrEnA, WrEnB;
always	@(posedge ClkIn or negedge Resetz)
   if (!Resetz)		{WrEnA, WrEnB}	<= 2'b10;
   else if (StmRst)	{WrEnA, WrEnB}	<= 2'b10;
   else if (CkEn)
      if (WrEnd)	{WrEnA, WrEnB}	<= {~WrEnA, WrEnA};

reg	[255:0]	WrData;
always	@(posedge ClkIn) if (CkEn)
   WrData	<= {HsIn, VsIn, DeIn, 13'b0, PixIn};

/************************************************
 *						*
 *		Input FIFO			*
 *		Stores 8 pixels per entry	*
 ************************************************/
reg	[8:0]	RdAdr;
wire	[255:0]	DOutA, DOutB;
infifo_8p	infifo_(
	.WrClk(ClkIn),		.RdClk(VipClk),
	.WrAdr(WrAdr),		.RdAdr(RdAdr),
	.WrEnA(WrEnA),		.WrEnB(WrEnB),
	.DIn(WrData),		.DOutA(DOutA),		.DOutB(DOutB)
	);

/************************************************
 *						*
 *		VIP clock domain		*
 *		@ 297 MHz			*
 *		Output 2 pixels per clock	*
 ************************************************/
reg	[3:1]	WrEnADly;
always	@(posedge VipClk)	WrEnADly	<= {WrEnADly[2:1], WrEnA};

wire	RdStP	= ^WrEnADly[3:2];	// Read start pulse

// Pixel counter: 0-3 for extracting 2 pixels at a time from 8 pixels
reg	[1:0]	PixCnt;		// Counts 0-3 (4 cycles to output 8 pixels)
reg		PixIdx;		// Pixel index, for 420 input
wire		RdEnd	= ~(PixIdx ^ YCbCr420In) & (PixCnt == 2'd3) & ((RdAdr + 1) >= FIFO_LEN);

always	@(posedge VipClk or negedge Resetz)
   if (!Resetz)			{RdAdr, PixIdx, PixCnt}		<= 0;
   else if (StmRst)		{RdAdr, PixIdx, PixCnt}		<= 0;
   else if (RdStP)		{RdAdr, PixIdx, PixCnt}		<= 0;
   else if (RdEnd)		{RdAdr, PixIdx, PixCnt}		<= {RdAdr, PixIdx, PixCnt};
   else begin
      if (PixCnt == 2'd3) begin
         // Move to next FIFO address after 4 output cycles
         if (YCbCr420In) begin
            if (PixIdx) begin
               RdAdr	<= RdAdr + 1;
               PixIdx	<= 0;
            end 
            else begin
               PixIdx	<= 1;
            end
         end else begin
            RdAdr	<= RdAdr + 1;
         end
         PixCnt		<= 0;
      end 
      else begin
         PixCnt		<= PixCnt + 1;
      end
   end

/************************************************************************/
reg		Vld0;		// Original valid
always	@(posedge VipClk or negedge Resetz)
   if (!Resetz)			Vld0		<= 0;
   else if (StmRst)		Vld0		<= 0;
   else if (RdStP)		Vld0		<= 1;
   else if (RdEnd)		Vld0		<= 0;

reg	[2:1]	VldDly;		// Valid delay
reg		Valid;
always	@(posedge VipClk)	{Valid, VldDly}		<= {VldDly, Vld0};

/************************************************************************/
reg		SelA;
always	@(posedge VipClk or negedge Resetz)
   if (!Resetz)			SelA		<= 1;
   else if (StmRst)		SelA		<= 1;
   else if (RdStP)		SelA		<= WrEnB;

reg   [3:1] SelADly;
always   @(posedge VipClk) SelADly     <= {SelADly[2:1], SelA};

reg   [2:1] PixIdxDly;
always   @(posedge VipClk) PixIdxDly     <= {PixIdxDly[1], PixIdx};

reg   [1:0] PixCntDly;
always   @(posedge VipClk) PixCntDly     <= PixCnt;

/************************************************************************
 * Extract 2 pixels from 8 pixels based on PixCnt
 * PixCnt = 0: Pixels 0-1 (bits 59:0)
 * PixCnt = 1: Pixels 2-3 (bits 119:60)
 * PixCnt = 2: Pixels 4-5 (bits 179:120)
 * PixCnt = 3: Pixels 6-7 (bits 239:180)
 ************************************************************************/
reg  [255:0]  ReMapDOutA, ReMapDOutB; // Remapping pixel for 420 and extraction
always   @(posedge VipClk) begin
   if(YCbCr420In) begin
      // For 420, duplicate Cb/Cr for each pair
      if(PixIdxDly[2]) begin
         case(PixCntDly)
            2'd0: begin
               ReMapDOutA[59:0] <= {DOutA[239:210], DOutA[239:210]};
               ReMapDOutB[59:0] <= {DOutB[239:210], DOutB[239:210]};
            end
            2'd1: begin
               ReMapDOutA[59:0] <= {DOutA[179:150], DOutA[179:150]};
               ReMapDOutB[59:0] <= {DOutB[179:150], DOutB[179:150]};
            end
            2'd2: begin
               ReMapDOutA[59:0] <= {DOutA[239:210], DOutA[239:210]};
               ReMapDOutB[59:0] <= {DOutB[239:210], DOutB[239:210]};
            end
            2'd3: begin
               ReMapDOutA[59:0] <= {DOutA[179:150], DOutA[179:150]};
               ReMapDOutB[59:0] <= {DOutB[179:150], DOutB[179:150]};
            end
         endcase
      end
      else begin
         case(PixCntDly)
            2'd0: begin
               ReMapDOutA[59:0] <= {DOutA[119:90], DOutA[119:90]};
               ReMapDOutB[59:0] <= {DOutB[119:90], DOutB[119:90]};
            end
            2'd1: begin
               ReMapDOutA[59:0] <= {DOutA[59:30], DOutA[59:30]};
               ReMapDOutB[59:0] <= {DOutB[59:30], DOutB[59:30]};
            end
            2'd2: begin
               ReMapDOutA[59:0] <= {DOutA[119:90], DOutA[119:90]};
               ReMapDOutB[59:0] <= {DOutB[119:90], DOutB[119:90]};
            end
            2'd3: begin
               ReMapDOutA[59:0] <= {DOutA[59:30], DOutA[59:30]};
               ReMapDOutB[59:0] <= {DOutB[59:30], DOutB[59:30]};
            end
         endcase
      end
   end
   else begin
      // For 444, extract 2 pixels at a time
      case(PixCntDly)
         2'd0: begin
            ReMapDOutA[59:0] <= DOutA[59:0];
            ReMapDOutB[59:0] <= DOutB[59:0];
         end
         2'd1: begin
            ReMapDOutA[59:0] <= DOutA[119:60];
            ReMapDOutB[59:0] <= DOutB[119:60];
         end
         2'd2: begin
            ReMapDOutA[59:0] <= DOutA[179:120];
            ReMapDOutB[59:0] <= DOutB[179:120];
         end
         2'd3: begin
            ReMapDOutA[59:0] <= DOutA[239:180];
            ReMapDOutB[59:0] <= DOutB[239:180];
         end
      endcase
   end
   ReMapDOutA[255:240] <= DOutA[255:240];
   ReMapDOutB[255:240] <= DOutB[255:240];
end

reg      HsOut, VsOut, DeOut;
reg   [59:0]  PixOut;
always   @(posedge VipClk) begin
   HsOut <= SelADly[3] ? ReMapDOutA[255]  : ReMapDOutB[255];
   VsOut <= SelADly[3] ? ReMapDOutA[254]  : ReMapDOutB[254];
   DeOut <= SelADly[3] ? ReMapDOutA[253]  : ReMapDOutB[253];
   PixOut   <= SelADly[3] ? ReMapDOutA[59:0]   : ReMapDOutB[59:0];
end

endmodule