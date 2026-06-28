//------------------------------------------------------------------------------
  //
  //  The confidential and proprietary information contained in this file may
  //  only be used by a person authorised under and to the extent permitted
  //  by a subsisting licensing agreement from XK Silicon.
  //
  //                   (C) COPYRIGHT 2020 XK Silicon.
  //                       ALL RIGHTS RESERVED
  //
  //  This entire notice must be reproduced on all copies of this file
  //  and copies of this file may only be made by a person if such person is
  //  permitted to do so under the terms of a subsisting license agreement
  //  from XK Silicon.
  //
  //  Revision       : 112933
  //  Release        : XK265
  //
//------------------------------------------------------------------------------
  //
  //  Filename       : sram_dp_behave.v
  //  Author         : Gan Liangyuu
  //  Status         : phase 002
  //  Reset          : 2022-04-20
  //  Description    : [rtl model] for [dual-port sram]
  //
//------------------------------------------------------------------------------

`include "defines.vh"

module sram_dp_behave(
  // global
  clk           ,
  // port a
  a_adr_i       ,
  a_val_wr_i    ,
  a_val_rd_i    ,
  a_dat_wr_i    ,
  a_dat_rd_o    ,
  // port b
  b_adr_i       ,
  b_val_wr_i    ,
  b_val_rd_i    ,
  b_dat_wr_i    ,
  b_dat_rd_o
);


//*** PARAMETER ****************************************************************

  // global
  parameter    KNOB_RNDOUT     = 1                  ;

  parameter    SIZE            = 10                 ;

  parameter    DATA_WD         = 10                 ;

  // derived
  localparam   SIZE_WD         = `FUNC_LOG2( SIZE ) ;


//*** INPUT/OUTPUT *************************************************************

  // global
  input                        clk                  ;

  // port0
  input      [SIZE_WD-1 :0]    a_adr_i              ;
  input                        a_val_wr_i           ;
  input                        a_val_rd_i           ;
  input      [DATA_WD-1 :0]    a_dat_wr_i           ;
  output reg [DATA_WD-1 :0]    a_dat_rd_o           ; 

  // port1
  input      [SIZE_WD-1 :0]    b_adr_i              ;
  input                        b_val_wr_i           ;
  input                        b_val_rd_i           ;
  input      [DATA_WD-1 :0]    b_dat_wr_i           ;
  output reg [DATA_WD-1 :0]    b_dat_rd_o           ; 


//*** WIRE/REG *****************************************************************

  integer                      lpIdx                ;

  reg        [DATA_WD-1 :0]    mem_array[SIZE-1 :0] ;


//*** MAIN BODY ****************************************************************

  // mem_array
  // synthesis translate_off
  generate
    if( KNOB_RNDOUT == 'd1 ) begin : enabRndOut
      initial begin
        for( lpIdx = 'd0 ;lpIdx < SIZE ;lpIdx = lpIdx + 'd1 ) begin
          `ifdef SIM_TOP
            //mem_array[lpIdx] = $random( `SIM_TOP.seed_r );
            mem_array[lpIdx] = $random ;
          `else
            mem_array[lpIdx] = $random ;
          `endif
        end
      end
    end
  endgenerate
  // synthesis translate_on
  always @(posedge clk ) begin
    if( a_val_wr_i ) begin
      mem_array[a_adr_i] <= a_dat_wr_i ;
    end
  end

  always @(posedge clk ) begin
    if( b_val_wr_i ) begin
      mem_array[b_adr_i] <= b_dat_wr_i ;
    end
  end

  // dat_o
  always @(posedge clk ) begin
    if( a_val_rd_i ) begin
        a_dat_rd_o <= mem_array[a_adr_i] ;
    end
    // synthesis translate_off
    else if( KNOB_RNDOUT == 'd1 ) begin
      `ifdef SIM_TOP
        //a_dat_rd_o <= $random( `SIM_TOP.seed_r );
        a_dat_rd_o <= $random ;
      `else
        a_dat_rd_o <= $random ;
      `endif
    end
    // synthesis translate_on
    else begin
        a_dat_rd_o <= 'dx ;
    end
  end

  always @(posedge clk ) begin
    if( b_val_rd_i ) begin
        b_dat_rd_o <= mem_array[b_adr_i] ;
    end
    // synthesis translate_off
    else if( KNOB_RNDOUT == 'd1 ) begin
      `ifdef SIM_TOP
        //b_dat_rd_o <= $random( `SIM_TOP.seed_r );
        b_dat_rd_o <= $random ;
      `else
        b_dat_rd_o <= $random ;
      `endif
    end
    // synthesis translate_on
    else begin
        b_dat_rd_o <= 'dx ;
    end
  end


//*** DEBUG ********************************************************************

  // log size
  initial begin
    #1 ;
    $display( "\t calling sram_dp_behave (%0dx%0d) @%m" ,SIZE ,DATA_WD );
  end

  // sanity check
  initial begin
    #1 ;
    if( SIZE < 'd32 ) begin
      $display( "\n\t SRAM WARNING: size of %m is too small! \n" );
    end
  end

  // sanity check
  initial begin
    #1 ;
    if( KNOB_RNDOUT == -'sd1 ) begin
      $display( "\n\t SRAM ERROR: KNOB_RNDOUT in %m is not configured! \n" );
      #1000 ;
      $finish ;
    end
  end

endmodule
