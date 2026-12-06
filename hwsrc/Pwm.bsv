package Pwm;

// 参数化超级 PWM 控制器：默认最小面积（纯周期/占空比/影子），按特性裁剪死区、极性、相移、硬件刹车、输入捕获、单脉冲、SDM 小数抖动与中断。

import Vector::*;
import RegIf::*;
import PwmRegs::*;
import Sdm::*;
import PwmMath::*;

function Reg#(t) roReg(t v) =
  interface Reg;
    method t _read = v;
    method Action _write(t x) = noAction;
  endinterface;

typedef struct {
  Bool     deadtime;
  Bool     polarity;
  Bool     phaseShift;
  Bool     faultBrake;
  Bool     capture;
  Bool     oneShot;
  Bool     dither;
  Bool     irq;
  Bit#(32) compMask;
} PwmCfg;

interface PwmPins#(numeric type channels);
  (* always_ready, result = "pwm"   *) method Bit#(channels) out;
  (* always_ready, result = "pwm_n" *) method Bit#(channels) outn;
  (* always_ready, always_enabled, prefix = "" *)
  method Action fault_in((* port = "pwm_fault" *) Bit#(1) v);
  (* always_ready, always_enabled, prefix = "" *)
  method Action cap_in((* port = "pwm_cap" *) Bit#(1) v);
endinterface

interface PwmIfc#(numeric type aw, numeric type dw, numeric type channels);
  interface RegIf#(aw, dw) regs;
  interface PwmPins#(channels) pins;
  (* always_ready *) method Bool irq;
  (* always_ready *) method Bool trig_out;
endinterface

module mkPwm#(PwmCfg cfg)(PwmIfc#(aw, dw, channels))
    provisos (Mul#(TDiv#(dw, 8), 8, dw), Add#(_a, 8, aw), Add#(_b, 16, dw),
              Add#(_c, 8, dw), Add#(_d, 1, dw), Add#(_e, channels, 8), Add#(_f, channels, 32), Add#(_g, channels, dw), Add#(_h, 32, dw));

  PwmRegsIfc#(aw, dw, channels) r <- mkPwmRegs(PwmRegsCfg {
    deadtime: cfg.deadtime, polarity: cfg.polarity, phaseShift: cfg.phaseShift,
    faultBrake: cfg.faultBrake, capture: cfg.capture, oneShot: cfg.oneShot,
    dither: cfg.dither, irq: cfg.irq
  });

  Reg#(Bit#(16)) cnt  <- mkReg(0);
  Reg#(Bit#(16)) div  <- mkReg(0);
  Reg#(Bool)     down <- mkReg(False);
  Vector#(channels, Reg#(Bit#(16))) act <- replicateM(mkReg(0));
  PulseWire wrap <- mkPulseWire;

  Wire#(Bit#(1)) faultPin <- mkDWire(0);
  Wire#(Bit#(1)) capPin   <- mkDWire(0);
  Wire#(Bit#(1)) faultClrW <- mkDWire(0);
  Wire#(Bit#(1)) capClrW   <- mkDWire(0);
  Wire#(Bit#(3)) irqClrW   <- mkDWire(0);
  Wire#(Bit#(3)) irqSetW   <- mkDWire(0);
  Wire#(Bit#(channels)) osTrigW <- mkDWire(0);

  // 硬件刹车锁存：一旦触发立即封锁全部输出直到软件清零
  Reg#(Bool) faultLatched = roReg(False);
  PulseWire  faultHit     <- mkPulseWire;
  if (cfg.faultBrake) begin
    faultLatched <- mkReg(False);
    rule check_fault;
      Bool active = (faultPin == (r.fault_pol == 1 ? 1'b0 : 1'b1));
      if (faultClrW == 1) begin
        faultLatched <= False;
      end else if (r.fault_en == 1 && active) begin
        if (!faultLatched) faultHit.send;
        faultLatched <= True;
      end
    endrule
    rule drive_fault_sts;
      r.fault_latched_in(pack(faultLatched));
    endrule
  end

  // 单脉冲门控：mask[i]=1 时，trig[i] 置位后仅放行一个完整周期
  Reg#(Bit#(channels)) osActive = roReg(0);
  if (cfg.oneShot) begin
    osActive <- mkReg(0);
    rule manage_oneshot;
      Bit#(channels) nxt = osActive;
      if (wrap) nxt = 0;
      if (osTrigW != 0) nxt = nxt | osTrigW;
      osActive <= nxt;
    endrule
  end

  // 一阶 Sigma-Delta 小数占空比抖动
  Vector#(channels, Reg#(Bit#(8)))  dithAcc   = replicate(roReg(0));
  Vector#(channels, Reg#(Bit#(1)))  dithCarry = replicate(roReg(0));
  if (cfg.dither) begin
    dithAcc   <- replicateM(mkReg(0));
    dithCarry <- replicateM(mkReg(0));
    rule step_dither (wrap || r.ctrl_en == 0);
      for (Integer i = 0; i < valueOf(channels); i = i + 1) begin
        if (r.ctrl_en == 0) begin
          dithAcc[i]   <= 0;
          dithCarry[i] <= 0;
        end else begin
          match {.c, .na} = sdm1Step(dithAcc[i], r.dither_frac[i]);
          dithCarry[i] <= pack(c);
          dithAcc[i]   <= na;
        end
      end
    endrule
  end

  rule tick (r.ctrl_en == 1 && !(cfg.faultBrake && faultLatched));
    if (div >= r.ctrl_presc) begin
      div <= 0;
      if (r.ctrl_align == 1) begin
        if (r.period == 0) begin cnt <= 0; wrap.send; end
        else if (down) begin
          if (cnt == 0) begin down <= False; cnt <= 1; wrap.send; end
          else cnt <= cnt - 1;
        end else begin
          if (cnt >= r.period) begin down <= True; cnt <= cnt - 1; end
          else cnt <= cnt + 1;
        end
      end else begin
        if (cnt >= r.period) begin cnt <= 0; wrap.send; end
        else cnt <= cnt + 1;
      end
    end else
      div <= div + 1;
  endrule

  rule shade;
    if (r.ctrl_imm == 1 || r.ctrl_en == 0 || wrap)
      for (Integer i = 0; i < valueOf(channels); i = i + 1)
        act[i] <= r.duty[i];
  endrule

  // 输入捕获：量出上升沿到上升沿周期与高电平脉宽
  Reg#(Bit#(1))  capPrev  = roReg(0);
  Reg#(Bit#(16)) capCnt   = roReg(0);
  Reg#(Bit#(16)) capHi    = roReg(0);
  Reg#(Bit#(16)) capLatP  = roReg(0);
  Reg#(Bit#(16)) capLatW  = roReg(0);
  Reg#(Bool)     capValid = roReg(False);
  Reg#(Bool)     capSeen  = roReg(False);
  PulseWire      capHit   <- mkPulseWire;
  if (cfg.capture) begin
    capPrev  <- mkReg(0);
    capCnt   <- mkReg(0);
    capHi    <- mkReg(0);
    capLatP  <- mkReg(0);
    capLatW  <- mkReg(0);
    capValid <- mkReg(False);
    capSeen  <- mkReg(False);
    rule do_capture;
      Bool nextCapValid = capValid;
      if (capClrW == 1) nextCapValid = False;
      if (r.cap_ctrl_en == 0) begin
        capPrev <= capPin;
        capCnt  <= 0;
        capHi   <= 0;
        capSeen <= False;
      end else begin
        Bool rise = (capPrev == 0 && capPin == 1);
        Bool fall = (capPrev == 1 && capPin == 0);
        capPrev <= capPin;
        if (rise) begin
          if (capSeen) begin
            capLatP      <= capCnt + 1;
            nextCapValid = True;
            capHit.send;
          end
          capSeen <= True;
          capCnt  <= 0;
        end else if (capSeen) begin
          capCnt <= capCnt + 1;
        end
        if (fall && capSeen) capLatW <= capCnt + 1;
      end
      capValid <= nextCapValid;
    endrule
    rule drive_cap_sts;
      r.cap_ctrl_valid_in(pack(capValid));
      r.cap_period_in(capLatP);
      r.cap_width_in(capLatW);
    endrule
  end

  // 中断状态汇总
  Reg#(Bit#(1)) irqWrap  = roReg(0);
  Reg#(Bit#(1)) irqFault = roReg(0);
  Reg#(Bit#(1)) irqCap   = roReg(0);
  if (cfg.irq) begin
    irqWrap  <- mkReg(0);
    irqFault <- mkReg(0);
    irqCap   <- mkReg(0);
    rule track_irq;
      Bit#(1) nw = irqWrap;
      Bit#(1) nf = irqFault;
      Bit#(1) nc = irqCap;
      if (irqClrW[0] == 1) nw = 0;
      if (irqClrW[1] == 1) nf = 0;
      if (irqClrW[2] == 1) nc = 0;
      if (irqSetW[0] == 1) nw = 1;
      if (irqSetW[1] == 1) nf = 1;
      if (irqSetW[2] == 1) nc = 1;
      if (wrap)     nw = 1;
      if (faultHit) nf = 1;
      if (capHit)   nc = 1;
      irqWrap  <= nw;
      irqFault <= nf;
      irqCap   <= nc;
    endrule
    rule drive_irq_sts;
      r.irq_sts_wrap_in(irqWrap);
      r.irq_sts_fault_in(irqFault);
      r.irq_sts_cap_in(irqCap);
    endrule
  end

  function Bool chanEnabled(Integer i);
    Bool osOk = !cfg.oneShot || (r.oneshot_mask[i] == 0) || (osActive[i] == 1);
    return (r.ctrl_en == 1) && !(cfg.faultBrake && faultLatched) && osOk;
  endfunction

  function Bit#(channels) rawOut();
    Bit#(channels) o = 0;
    for (Integer i = 0; i < valueOf(channels); i = i + 1) begin
      Bit#(16) effDuty = act[i] + (cfg.dither ? zeroExtend(dithCarry[i]) : 0);
      Bool active = cfg.phaseShift
        ? phaseCompare(cnt, r.period, effDuty, r.phase[i])
        : (cnt < effDuty);
      if (chanEnabled(i) && active) o[i] = 1;
    end
    return o;
  endfunction

  Vector#(channels, Reg#(Bit#(8))) dz = replicate(roReg(0));
  Reg#(Bit#(channels)) prev = roReg(0);
  if (cfg.deadtime) begin
    dz   <- replicateM(mkReg(0));
    prev <- mkReg(0);
    rule guard;
      let raw = rawOut();
      prev <= raw;
      for (Integer i = 0; i < valueOf(channels); i = i + 1)
        if (raw[i] != prev[i]) dz[i] <= r.dead;
        else if (dz[i] != 0) dz[i] <= dz[i] - 1;
    endrule
  end

  function Bool live(Integer i) = !cfg.deadtime || dz[i] == 0;
  function Bool hasComp(Integer i) = cfg.compMask[i] == 1;
  function Bit#(1) polXor(Integer i) = cfg.polarity ? r.pol_invert[i] : 1'b0;

  Bit#(8) ch8 = fromInteger(valueOf(channels));
  Bit#(32) capBits = {
    ch8, 16'h0000,
    pack(cfg.irq), pack(cfg.dither), pack(cfg.oneShot), pack(cfg.capture),
    pack(cfg.faultBrake), pack(cfg.phaseShift), pack(cfg.polarity), pack(cfg.deadtime)
  };
  rule drive_id;
    r.arch_id_in(32'h0600_0002);
    r.cap_in(capBits);
    r.version_in(32'h0001_0000);
  endrule

  interface RegIf regs;
    method ActionValue#(RegRsp#(dw)) access(RegReq#(aw, dw) req);
      if (req.write) begin
        Bit#(8) a = truncate(req.addr);
        if (cfg.oneShot && a == 8'h0C && req.wstrb[0] == 1)
          osTrigW <= truncate(req.wdata);
        if (cfg.faultBrake && a == 8'h90 && req.wstrb[0] == 1)
          faultClrW <= req.wdata[2];
        if (cfg.capture && a == 8'h94 && req.wstrb[0] == 1)
          capClrW <= req.wdata[1];
        if (cfg.irq && a == 8'hA4 && req.wstrb[0] == 1)
          irqClrW <= req.wdata[2:0];
        if (cfg.irq && a == 8'hAC && req.wstrb[0] == 1)
          irqSetW <= req.wdata[2:0];
      end
      let rsp <- r.regs.access(req);
      return rsp;
    endmethod
  endinterface
  interface PwmPins pins;
    method Bit#(channels) out;
      Bit#(channels) o = 0;
      let raw = rawOut();
      for (Integer i = 0; i < valueOf(channels); i = i + 1) begin
        Bit#(1) v = (raw[i] == 1 && live(i)) ? 1'b1 : 1'b0;
        o[i] = v ^ polXor(i);
      end
      return o;
    endmethod
    method Bit#(channels) outn;
      Bit#(channels) o = 0;
      let raw = rawOut();
      for (Integer i = 0; i < valueOf(channels); i = i + 1) begin
        Bit#(1) v = (hasComp(i) && raw[i] == 0 && live(i) && chanEnabled(i)) ? 1'b1 : 1'b0;
        o[i] = v ^ polXor(i);
      end
      return o;
    endmethod
    method Action fault_in(Bit#(1) v); faultPin <= v; endmethod
    method Action cap_in(Bit#(1) v);   capPin <= v;   endmethod
  endinterface
  method Bool trig_out = wrap;
  method Bool irq = cfg.irq && (
    (irqWrap == 1 && r.irq_en_wrap == 1) ||
    (irqFault == 1 && r.irq_en_fault == 1) ||
    (irqCap == 1 && r.irq_en_cap == 1)
  );
endmodule

endpackage
