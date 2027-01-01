// SPDX-FileCopyrightText: 2026 Chili.CHIPS
//
// SPDX-License-Identifier: BSD-3-Clause
//
// qa-kit example: an LED that blinks, and toggles its rate on a button press.
// Small, but it keeps the rules the lint checks: one flop per data pin that
// drives only the pin, a synchronised reset, a tick that is a flop's output,
// no initial values.

module blinky #(
    parameter int unsigned DIV_FAST = 4,
    parameter int unsigned DIV_SLOW = 8
) (
    input  logic clk,
    input  logic arst_n,  // asynchronous reset, from a pin
    input  logic btn,     // asynchronous button, from a pin
    output logic led
);

  localparam int unsigned CW = (DIV_SLOW > DIV_FAST) ? DIV_SLOW : DIV_FAST;

  // reset: asserted at once, released on the clock
  logic rst_meta;
  logic rst_n;

  always_ff @(posedge clk or negedge arst_n) begin
    if (!arst_n) begin
      rst_meta <= 1'b0;
      rst_n    <= 1'b0;
    end
    else begin
      rst_meta <= 1'b1;
      rst_n    <= rst_meta;
    end
  end

  // button: the pin flop first (it can sit in the I/O block), then a second
  // synchroniser stage and the edge
  logic btn_pin;
  logic btn_meta;
  logic btn_prev;
  logic slow;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      btn_pin  <= 1'b0;
      btn_meta <= 1'b0;
      btn_prev <= 1'b0;
      slow     <= 1'b0;
    end
    else begin
      btn_pin  <= btn;
      btn_meta <= btn_pin;
      btn_prev <= btn_meta;
      if (btn_meta & ~btn_prev) begin
        slow <= ~slow;
      end
    end
  end

  // divider: the tick is a flop; the LED state loads on it
  logic [CW-1:0] cnt;
  logic          tick;
  logic          led_state;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      cnt       <= '0;
      tick      <= 1'b0;
      led_state <= 1'b0;
    end
    else begin
      cnt  <= cnt + 1'b1;
      tick <= slow ? (cnt[DIV_SLOW-1:0] == '1) : (cnt[DIV_FAST-1:0] == '1);
      if (tick) begin
        led_state <= ~led_state;
      end
    end
  end

  // the pin flop: it drives the pin only, so it can sit in the I/O block
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      led <= 1'b0;
    end
    else begin
      led <= led_state;
    end
  end

endmodule
