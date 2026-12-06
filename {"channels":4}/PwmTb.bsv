package PwmTb;

import RegIf::*;
import Pwm::*;

typedef enum {
  Setup, Low, SetHigh, High, SetMid, Mid, Check,
  SetGlit, ArmGlit, ChkGlit, SetImm, ArmImm, ChkImm,
  SetZero, CheckZero, SuperSetup, SuperRun, SuperCapChk, Done
} Phase deriving (Bits, Eq);

(* synthesize *)
module mkPwmTb(Empty);
  PwmIfc#(8, 32, 4) d <- mkPwm(PwmCfg { deadtime: False, polarity: False, phaseShift: False, faultBrake: False, capture: False, oneShot: False, dither: False, irq: False, compMask: 255 });

  Reg#(Phase)    ph      <- mkReg(Setup);
  Reg#(Bit#(16)) s       <- mkReg(0);
  Reg#(Bit#(32)) cyc     <- mkReg(0);
  Reg#(Bool)     bad     <- mkReg(False);
  Reg#(Bool)     badObs  <- mkReg(False);
  Reg#(Bool)     prevOut <- mkReg(False);
  Reg#(Bool)     sawHiChN <- mkReg(False);
  Reg#(Bit#(2))  sawHi   <- mkReg(0);
  Reg#(Bit#(2))  sawLo   <- mkReg(0);
  Reg#(Bit#(2))  sawDead <- mkReg(0);
  Integer chans = 4;

  Bool rose = !prevOut && d.pins.out[0] == 1;

  rule observe;
    let o  = d.pins.out;
    let on = d.pins.outn;
    prevOut <= o[0] == 1;
    if (chans > 1 && o[chans - 1] == 1) sawHiChN <= True;
    if (o[0] == 1 && on[0] == 1 && ph != SuperSetup && ph != SuperRun && ph != SuperCapChk) begin
      $display("FAIL shoot-through: out[0] and outn[0] high together");
      badObs <= True;
    end
    if ((ph == Low || ph == High || ph == Mid || ph == CheckZero) && s > 0) begin
      if (o[0] == 1) sawHi <= 2'b11;
      if (o[0] == 0) sawLo <= 2'b11;
      if (o[0] == 0 && on[0] == 0) sawDead <= 2'b11;
    end
  endrule

  rule tick_;
    cyc <= cyc + 1;
    if (cyc > 40000) begin
      $display("TIMEOUT in phase %0d", pack(ph));
      $finish(1);
    end
  endrule

  function Action wr(Bit#(8) addr, Bit#(32) v) = action
    let _ <- d.regs.access(RegReq { addr: addr, write: True, wdata: v, wstrb: 4'hF });
  endaction;

  rule setup (ph == Setup);
    case (s)
      0: wr(8'h04, 7);
      1: wr(8'h10, 0);
      2: wr(8'h40, 3);
      3: wr(8'h1c, 2);
      4: wr(8'h00, 32'h00000001);
      default: begin ph <= Low; sawHi <= 0; sawLo <= 0; end
    endcase
    if (s < 5) s <= s + 1; else s <= 0;
  endrule

  rule low (ph == Low);
    if (s > 21) begin
      if (sawHi[0] == 1) begin
        $display("FAIL duty is zero but the output went high");
        bad <= True;
      end
      ph <= SetHigh;
      s  <= 0;
    end else s <= s + 1;
  endrule

  rule setHigh (ph == SetHigh);
    if (s == 0) wr(8'h10, 8);
    if (s == 0) begin sawLo <= 0; sawHi <= 0; end
    if (s == 1) begin ph <= High; s <= 0; end
    else s <= s + 1;
  endrule

  rule high (ph == High);
    if (s > 21) begin
      if (sawLo[0] == 1) begin
        $display("FAIL duty covers the whole period but the output went low");
        bad <= True;
      end
      ph <= SetMid;
      s  <= 0;
    end else s <= s + 1;
  endrule

  rule setMid (ph == SetMid);
    if (s == 0) wr(8'h10, 4);
    if (s == 0) begin sawLo <= 0; sawHi <= 0; sawDead <= 0; end
    if (s == 1) begin ph <= Mid; s <= 0; end
    else s <= s + 1;
  endrule

  rule mid (ph == Mid);
    if (s > 28) begin ph <= Check; s <= 0; end
    else s <= s + 1;
  endrule

  rule check (ph == Check);
    let x <- d.regs.access(RegReq { addr: 8'h10, write: False, wdata: 0, wstrb: 4'hF });
    Bool wrong = False;
    if (sawHi[0] == 0 || sawLo[0] == 0) begin
      $display("FAIL a mid duty did not toggle");
      wrong = True;
    end
    if (sawDead[1] == 1) begin
      $display("FAIL deadtime disabled but both outputs went low simultaneously");
      wrong = True;
    end
    if (chans > 1 && !sawHiChN) begin
      $display("FAIL last channel never went high");
      wrong = True;
    end
    if (wrong) bad <= True;
    ph <= SetGlit;
    s  <= 0;
  endrule

  rule setGlit (ph == SetGlit);
    case (s)
      0: wr(8'h40, 0);
      1: wr(8'h10, 6);
      default: noAction;
    endcase
    if (s > 2) begin ph <= ArmGlit; s <= 0; end
    else s <= s + 1;
  endrule

  rule armGlit (ph == ArmGlit);
    if (rose) begin wr(8'h10, 0); ph <= ChkGlit; s <= 0; end
  endrule

  rule chkGlit (ph == ChkGlit);
    if (s == 2 && d.pins.out[0] == 0) begin
      $display("FAIL a duty write mid pulse cut the pulse short: no shadow");
      bad <= True;
    end
    if (s > 3) begin ph <= SetImm; s <= 0; end
    else s <= s + 1;
  endrule

  rule setImm (ph == SetImm);
    case (s)
      0: wr(8'h10, 6);
      1: wr(8'h00, 32'h00000005);
      default: noAction;
    endcase
    if (s > 2) begin ph <= ArmImm; s <= 0; end
    else s <= s + 1;
  endrule

  rule armImm (ph == ArmImm);
    if (rose) begin wr(8'h10, 0); ph <= ChkImm; s <= 0; end
  endrule

  rule chkImm (ph == ChkImm);
    if (s == 2 && d.pins.out[0] == 1) begin
      $display("FAIL imm is set but the duty write still waited for the boundary");
      bad <= True;
    end
    if (s > 3) begin ph <= SetZero; s <= 0; end
    else s <= s + 1;
  endrule

  rule setZero (ph == SetZero);
    case (s)
      0: wr(8'h00, 0);
      1: wr(8'h04, 0);
      2: wr(8'h10, 1);
      3: wr(8'h00, 32'h00000003);
      default: noAction;
    endcase
    if (s > 8) begin ph <= CheckZero; s <= 0; end
    else s <= s + 1;
  endrule

  rule checkZero (ph == CheckZero);
    if (s == 0) sawLo <= 0;
    if (s > 120) begin
      if (sawLo[0] == 1) begin
        $display("FAIL center aligned with a zero period wrapped");
        bad <= True;
      end
      ph <= Done;
      s  <= 0;
    end else s <= s + 1;
  endrule

  rule drive_pins;
    d.pins.fault_in(0);
    d.pins.cap_in(0);
  endrule

  rule fin (ph == Done);
    Bool anyBad = bad || badObs;
    if (anyBad) $display("FAILED");
    else $display("PASS pwm");
    $finish(anyBad ? 1 : 0);
  endrule
endmodule

endpackage
