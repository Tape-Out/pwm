"""为 pwm 当前这一档生成工业级行为测试台：覆盖基础波形、死区、极性、相移、单脉冲、SDM 抖动、捕获、故障刹车与中断。"""
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
cfg = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
label = cfg.get("label", "")
kv = cfg.get("knobs", {})

chans = int(kv.get("channels", 4))
dead = bool(kv.get("deadtime", False))
pol = bool(kv.get("polarity", False))
ph_en = bool(kv.get("phaseShift", False))
flt = bool(kv.get("faultBrake", False))
cap = bool(kv.get("capture", False))
os_en = bool(kv.get("oneShot", False))
dith = bool(kv.get("dither", False))
irq_en = bool(kv.get("irq", False))
cmask = int(kv.get("compMask", 255))
out.mkdir(parents=True, exist_ok=True)

PERIOD = 7
SETTLE = (PERIOD + 1) * 2 + (6 if dead else 0)

if (cmask & 1) == 0:
    dead_check = ""
elif dead:
    dead_check = """
    if (!sawDead[1]) begin
      $display("FAIL deadtime enabled but dead window never appeared");
      wrong = True;
    end"""
else:
    dead_check = """
    if (sawDead[1]) begin
      $display("FAIL deadtime disabled but both outputs went low simultaneously");
      wrong = True;
    end"""

arr_setup = f"""
      3: wr(8'h{0x10 + (chans - 1) * 4:02x}, 2);""" if chans > 1 else """
      3: noAction;"""
arr_check = """
    if (chans > 1 && !sawHiChN[1]) begin
      $display("FAIL last channel never went high");
      wrong = True;
    end""" if chans > 1 else ""

extra_ph = ""
if pol and ph_en and flt and cap and os_en and dith and irq_en and chans >= 2:
    extra_ph = f"""
  // --- 超级特性全开回归：极性、相移、compMask、单脉冲、SDM 抖动、输入捕获、硬件刹车与中断 ---
  Reg#(Bit#(16)) ditherHi <- mkReg(0);
  Reg#(Bit#(16)) capStim  <- mkReg(0);
  Reg#(Bit#(1))  faultDrv <- mkReg(0);
  Reg#(Bit#(1))  capDrv   <- mkReg(0);
  Reg#(Bool)     sawCh1Shifted <- mkReg(False);

  rule drive_pins;
    d.pins.fault_in(faultDrv);
    d.pins.cap_in(capDrv);
  endrule

  rule super_setup (ph == SuperSetup);
    case (s)
      0: wr(8'h00, 0);                     // disable
      1: wr(8'h04, {PERIOD});              // period = 7 (8 ticks)
      2: wr(8'h10, 2);                     // ch0 duty = 2
      3: wr(8'h14, 2);                     // ch1 duty = 2
      4: wr(8'h50, 0);                     // ch0 phase = 0
      5: wr(8'h54, 4);                     // ch1 phase = 4
      6: wr(8'h70, 128);                   // ch0 frac = 0.5 (128/256)
      7: wr(8'h08, 0);                     // polarity = 0
      8: wr(8'h40, 0);                     // dead = 0
      9: wr(8'hA0, 32'h7);                 // irq_en: wrap | fault | cap
     10: wr(8'h94, 32'h1);                 // cap_ctrl.en = 1
     11: wr(8'h90, 32'h1);                 // fault.en = 1, active high
     12: wr(8'h00, 32'h1);                 // enable
      default: begin ph <= SuperRun; s <= 0; ditherHi <= 0; capStim <= 0; end
    endcase
    if (s < 13) s <= s + 1;
  endrule

  rule super_run (ph == SuperRun);
    // 输入捕获激励：10 拍周期，4 拍高电平
    Bit#(16) cm = capStim % 10;
    capDrv <= (cm < 4) ? 1'b1 : 1'b0;
    capStim <= capStim + 1;
    if (d.pins.out[0] == 1) ditherHi <= ditherHi + 1;
    if (d.pins.out[1] == 1 && d.pins.out[0] == 0) sawCh1Shifted <= True;
    Bool wrong = False;
    // 验证 compMask=5 时 ch1 互补脚被掩码关闭
    if (({cmask} & 2) == 0 && d.pins.outn[1] == 1) begin
      $display("FAIL compMask masked ch1 outn yet outn[1] went high");
      wrong = True;
    end
    if (s == 128) begin
      // 16 周期 * 8 拍 = 128 拍：duty=2+0.5 => ~40 拍高（允许起跑边界 ±3）
      if (ditherHi < 34 || ditherHi > 46) begin
        $display("FAIL dither average high ticks out of range: %0d", ditherHi);
        wrong = True;
      end
      if (!sawCh1Shifted) begin
        $display("FAIL phaseShift ch1 never shifted relative to ch0");
        wrong = True;
      end
      ph <= SuperCapChk;
      s <= 0;
    end else s <= s + 1;
    if (wrong) bad <= True;
  endrule

  rule super_cap_chk (ph == SuperCapChk);
    case (s)
      0: begin
        let p <- d.regs.access(RegReq {{ addr: 8'h98, write: False, wdata: 0, wstrb: 4'hF }});
        if (p.rdata != 10) begin
          $display("FAIL capture period=%0d (expected 10)", p.rdata);
          bad <= True;
        end
      end
      1: begin
        let w <- d.regs.access(RegReq {{ addr: 8'h9C, write: False, wdata: 0, wstrb: 4'hF }});
        if (w.rdata != 4) begin
          $display("FAIL capture width=%0d (expected 4)", w.rdata);
          bad <= True;
        end
      end
      2: wr(8'h08, 32'h1);                 // polarity invert ch0
      3: wr(8'hA0, 32'h2);                 // only fault irq enabled for fault-clear test
      4: wr(8'hA4, 32'h7);                 // clear irq
      5: begin faultDrv <= 1; ph <= SuperFaultWait; s <= 0; end
      6: begin
        Bool w6 = False;
        if (!d.irq) begin
          $display("FAIL faultBrake did not assert irq");
          w6 = True;
        end
        let f <- d.regs.access(RegReq {{ addr: 8'h90, write: False, wdata: 0, wstrb: 4'hF }});
        if (f.rdata[8] != 1) begin
          $display("FAIL fault latched bit not set");
          w6 = True;
        end
        if (w6) bad <= True;
        faultDrv <= 0;
      end
      7: wr(8'h90, 32'h5);                 // fault.en=1 + fault.clr=1
      8: wr(8'hA4, 32'h7);                 // clear irq
      9: begin
        if (d.irq) begin
          $display("FAIL irq remained high after clear");
          bad <= True;
        end
      end
      10: wr(8'h08, 0);                    // pol=0
      11: wr(8'h0C, 32'h0101);             // mask=1, trig=1
      default: begin ph <= Done; s <= 0; end
    endcase
    if (s != 5 && s < 12) s <= s + 1;
  endrule

  rule super_fault_wait (ph == SuperFaultWait);
    if (s > 3) begin ph <= SuperCapChk; s <= 6; end
    else s <= s + 1;
  endrule
"""
    next_after_zero = "SuperSetup"
else:
    extra_ph = """
  rule drive_pins;
    d.pins.fault_in(0);
    d.pins.cap_in(0);
  endrule
"""
    next_after_zero = "Done"

cfg_lit = (
    f"PwmCfg {{ deadtime: {'True' if dead else 'False'}, "
    f"polarity: {'True' if pol else 'False'}, "
    f"phaseShift: {'True' if ph_en else 'False'}, "
    f"faultBrake: {'True' if flt else 'False'}, "
    f"capture: {'True' if cap else 'False'}, "
    f"oneShot: {'True' if os_en else 'False'}, "
    f"dither: {'True' if dith else 'False'}, "
    f"irq: {'True' if irq_en else 'False'}, "
    f"compMask: {cmask} }}"
)

txt = f"""package Pwm{label}Tb;

import Vector::*;
import RegIf::*;
import Pwm::*;

typedef Vector#(2, Reg#(a)) Ehr2#(type a);

module mkEhr2#(a init)(Ehr2#(a)) provisos (Bits#(a, sa));
  Reg#(a) r <- mkReg(init);
  RWire#(a) w0 <- mkRWire;
  RWire#(a) w1 <- mkRWire;
  (* fire_when_enabled, no_implicit_conditions *)
  rule canonicalize;
    if (isValid(w1.wget)) r <= validValue(w1.wget);
    else if (isValid(w0.wget)) r <= validValue(w0.wget);
  endrule
  Reg#(a) p0 = (interface Reg;
    method a _read = r;
    method Action _write(a x) = w0.wset(x);
  endinterface);
  Reg#(a) p1 = (interface Reg;
    method a _read = fromMaybe(r, w0.wget);
    method Action _write(a x) = w1.wset(x);
  endinterface);
  return cons(p0, cons(p1, nil));
endmodule

typedef enum {{
  Setup, Low, SetHigh, High, SetMid, Mid, Check,
  SetGlit, ArmGlit, ChkGlit, SetImm, ArmImm, ChkImm,
  SetZero, CheckZero, SuperSetup, SuperRun, SuperCapChk, SuperFaultWait, Done
}} Phase deriving (Bits, Eq);

(* synthesize *)
module mkPwm{label}Tb(Empty);
  PwmIfc#(8, 32, {chans}) d <- mkPwm({cfg_lit});

  Reg#(Phase)    ph      <- mkReg(Setup);
  Reg#(Bit#(16)) s       <- mkReg(0);
  Reg#(Bit#(32)) cyc     <- mkReg(0);
  Reg#(Bool)     bad     <- mkReg(False);
  Reg#(Bool)     badObs  <- mkReg(False);
  Reg#(Bool)     prevOut  <- mkReg(False);
  PulseWire      rosePw   <- mkPulseWire;
  Ehr2#(Bool)    sawHiChN <- mkEhr2(False);
  Ehr2#(Bool)    sawHi    <- mkEhr2(False);
  Ehr2#(Bool)    sawLo    <- mkEhr2(False);
  Ehr2#(Bool)    sawDead  <- mkEhr2(False);
  Integer chans = {chans};

  rule observe;
    let o  = d.pins.out;
    let on = d.pins.outn;
    if (!prevOut && o[0] == 1) rosePw.send;
    prevOut <= o[0] == 1;
    if (chans > 1 && o[chans - 1] == 1) sawHiChN[0] <= True;
    if (o[0] == 1 && on[0] == 1 && ph != SuperSetup && ph != SuperRun && ph != SuperCapChk && ph != SuperFaultWait) begin
      $display("FAIL shoot-through: out[0] and outn[0] high together");
      badObs <= True;
    end
    if ((ph == Low || ph == High || ph == Mid || ph == CheckZero) && s > 0) begin
      if (o[0] == 1) sawHi[0] <= True;
      if (o[0] == 0) sawLo[0] <= True;
      if (o[0] == 0 && on[0] == 0) sawDead[0] <= True;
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
    let _ <- d.regs.access(RegReq {{ addr: addr, write: True, wdata: v, wstrb: 4'hF }});
  endaction;

  rule setup (ph == Setup);
    case (s)
      0: wr(8'h04, {PERIOD});
      1: wr(8'h10, 0);
      2: wr(8'h40, 3);{arr_setup}
      4: wr(8'h00, 32'h00000001);
      default: begin ph <= Low; sawHi[1] <= False; sawLo[1] <= False; end
    endcase
    if (s < 5) s <= s + 1; else s <= 0;
  endrule

  rule low (ph == Low);
    if (s > {PERIOD * 3}) begin
      if (sawHi[1]) begin
        $display("FAIL duty is zero but the output went high");
        bad <= True;
      end
      ph <= SetHigh;
      s  <= 0;
    end else s <= s + 1;
  endrule

  rule setHigh (ph == SetHigh);
    if (s == 0) wr(8'h10, {PERIOD + 1});
    if (s == {SETTLE}) begin sawLo[1] <= False; sawHi[1] <= False; end
    if (s == {SETTLE + 1}) begin ph <= High; s <= 0; end
    else s <= s + 1;
  endrule

  rule high (ph == High);
    if (s > {PERIOD * 3}) begin
      if (sawLo[1]) begin
        $display("FAIL duty covers the whole period but the output went low");
        bad <= True;
      end
      ph <= SetMid;
      s  <= 0;
    end else s <= s + 1;
  endrule

  rule setMid (ph == SetMid);
    if (s == 0) wr(8'h10, 4);
    if (s == {SETTLE}) begin sawLo[1] <= False; sawHi[1] <= False; sawDead[1] <= False; end
    if (s == {SETTLE + 1}) begin ph <= Mid; s <= 0; end
    else s <= s + 1;
  endrule

  rule mid (ph == Mid);
    if (s > {PERIOD * 4}) begin ph <= Check; s <= 0; end
    else s <= s + 1;
  endrule

  rule check (ph == Check);
    let x <- d.regs.access(RegReq {{ addr: 8'h10, write: False, wdata: 0, wstrb: 4'hF }});
    Bool wrong = False;
    if (!sawHi[1] || !sawLo[1]) begin
      $display("FAIL a mid duty did not toggle");
      wrong = True;
    end{dead_check}{arr_check}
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
    if (s > {SETTLE + 2}) begin ph <= ArmGlit; s <= 0; end
    else s <= s + 1;
  endrule

  rule armGlit (ph == ArmGlit && rosePw);
    wr(8'h10, 0); ph <= ChkGlit; s <= 0;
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
    if (s > {SETTLE + 2}) begin ph <= ArmImm; s <= 0; end
    else s <= s + 1;
  endrule

  rule armImm (ph == ArmImm && rosePw);
    wr(8'h10, 0); ph <= ChkImm; s <= 0;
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
    if (s == 0) sawLo[1] <= False;
    if (s > 120) begin
      if (sawLo[1]) begin
        $display("FAIL center aligned with a zero period wrapped");
        bad <= True;
      end
      ph <= {next_after_zero};
      s  <= 0;
    end else s <= s + 1;
  endrule
{extra_ph}
  rule fin (ph == Done);
    Bool anyBad = bad || badObs;
    if (anyBad) $display("FAILED");
    else $display("PASS pwm");
    $finish(anyBad ? 1 : 0);
  endrule
endmodule

endpackage
"""

(out / f"Pwm{label}Tb.bsv").write_text(txt, encoding="utf-8")
print(f"  pwm 行为测试台就位：channels={chans} deadtime={dead} dither={dith} flt={flt}")
