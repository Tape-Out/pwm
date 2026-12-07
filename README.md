<div align="center">

<h1>pwm</h1>

<a href="https://github.com/Tape-Out/xrspec"><img alt="spec" src="https://img.shields.io/badge/spec-v0.3-2E3440?style=flat-square"></a>
<img alt="lang" src="https://img.shields.io/badge/lang-BSV+BH-4C6A92?style=flat-square">
<a href="LICENSE-MIT"><img alt="MIT" src="https://img.shields.io/badge/MIT-5E81AC?style=flat-square"></a>
<a href="LICENSE-APACHE"><img alt="Apache-2.0" src="https://img.shields.io/badge/Apache--2.0-6D8CB5?style=flat-square"></a>
<a href="LICENSE-MULAN"><img alt="MulanPSL-2.0" src="https://img.shields.io/badge/MulanPSL--2.0-8FC6D6?style=flat-square"></a>

<sub>Superclass PWM with minimal default silicon and optional deadtime, polarity, phase shift, fault brake, capture, one-shot, SDM dither, and IRQ.</sub>

</div>

<hr>

<h3>Configuration</h3>

<div align="center">
<table>
<tr><th align="center" valign="middle"><small>Knob</small></th><th align="center" valign="middle"><small>Default</small></th><th align="center" valign="middle"><small>Type / Domain</small></th><th align="center" valign="middle"><small>Description</small></th></tr>
<tr><td align="center" valign="middle"><small><code>channels</code></small></td><td align="center" valign="middle"><small><code>4</code></small></td><td align="center" valign="middle"><small><code>[1, 8]</code></small></td><td align="center" valign="middle"><small>Parameter channels</small></td></tr>
<tr><td align="center" valign="middle"><small><code>deadtime</code></small></td><td align="center" valign="middle"><small><code>False</code></small></td><td align="center" valign="middle"><small><code>bool</code></small></td><td align="center" valign="middle"><small>Feature toggle deadtime</small></td></tr>
<tr><td align="center" valign="middle"><small><code>polarity</code></small></td><td align="center" valign="middle"><small><code>False</code></small></td><td align="center" valign="middle"><small><code>bool</code></small></td><td align="center" valign="middle"><small>Feature toggle polarity</small></td></tr>
<tr><td align="center" valign="middle"><small><code>phaseShift</code></small></td><td align="center" valign="middle"><small><code>False</code></small></td><td align="center" valign="middle"><small><code>bool</code></small></td><td align="center" valign="middle"><small>Feature toggle phaseShift</small></td></tr>
<tr><td align="center" valign="middle"><small><code>faultBrake</code></small></td><td align="center" valign="middle"><small><code>False</code></small></td><td align="center" valign="middle"><small><code>bool</code></small></td><td align="center" valign="middle"><small>Feature toggle faultBrake</small></td></tr>
<tr><td align="center" valign="middle"><small><code>capture</code></small></td><td align="center" valign="middle"><small><code>False</code></small></td><td align="center" valign="middle"><small><code>bool</code></small></td><td align="center" valign="middle"><small>Feature toggle capture</small></td></tr>
<tr><td align="center" valign="middle"><small><code>oneShot</code></small></td><td align="center" valign="middle"><small><code>False</code></small></td><td align="center" valign="middle"><small><code>bool</code></small></td><td align="center" valign="middle"><small>Feature toggle oneShot</small></td></tr>
<tr><td align="center" valign="middle"><small><code>dither</code></small></td><td align="center" valign="middle"><small><code>False</code></small></td><td align="center" valign="middle"><small><code>bool</code></small></td><td align="center" valign="middle"><small>Feature toggle dither</small></td></tr>
<tr><td align="center" valign="middle"><small><code>irq</code></small></td><td align="center" valign="middle"><small><code>False</code></small></td><td align="center" valign="middle"><small><code>bool</code></small></td><td align="center" valign="middle"><small>Feature toggle irq</small></td></tr>
<tr><td align="center" valign="middle"><small><code>compMask</code></small></td><td align="center" valign="middle"><small><code>255</code></small></td><td align="center" valign="middle"><small><code>bool</code></small></td><td align="center" valign="middle"><small>Feature toggle compMask</small></td></tr>
</table>
</div>

<details>
<summary><sub>Register Map</sub></summary>

<br />

<div align="center">
<table>
<tr><th align="center" valign="middle"><small>Offset</small></th><th align="center" valign="middle"><small>Register</small></th><th align="center" valign="middle"><small>Description</small></th></tr>
<tr><td align="center" valign="middle"><small><code>0x000</code></small></td><td align="center" valign="middle"><small><code>ctrl</code></small></td><td align="center" valign="middle"><small>control</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x004</code></small></td><td align="center" valign="middle"><small><code>period</code></small></td><td align="center" valign="middle"><small>period</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x008</code></small></td><td align="center" valign="middle"><small><code>pol</code></small></td><td align="center" valign="middle"><small>output polarity invert mask</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x00C</code></small></td><td align="center" valign="middle"><small><code>oneshot</code></small></td><td align="center" valign="middle"><small>one-shot channel mask and trigger</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x010</code></small></td><td align="center" valign="middle"><small><code>duty</code></small></td><td align="center" valign="middle"><small>duty per channel</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x040</code></small></td><td align="center" valign="middle"><small><code>dead</code></small></td><td align="center" valign="middle"><small>dead time</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x050</code></small></td><td align="center" valign="middle"><small><code>phase</code></small></td><td align="center" valign="middle"><small>phase offset per channel</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x070</code></small></td><td align="center" valign="middle"><small><code>dither</code></small></td><td align="center" valign="middle"><small>fractional duty (8-bit SDM) per channel</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x090</code></small></td><td align="center" valign="middle"><small><code>fault</code></small></td><td align="center" valign="middle"><small>hardware fault brake control and status</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x094</code></small></td><td align="center" valign="middle"><small><code>cap_ctrl</code></small></td><td align="center" valign="middle"><small>input capture control and clear</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x098</code></small></td><td align="center" valign="middle"><small><code>cap_period</code></small></td><td align="center" valign="middle"><small>captured period ticks</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x09C</code></small></td><td align="center" valign="middle"><small><code>cap_width</code></small></td><td align="center" valign="middle"><small>captured high pulse width ticks</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x0A0</code></small></td><td align="center" valign="middle"><small><code>irq_en</code></small></td><td align="center" valign="middle"><small>interrupt enable</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x0A4</code></small></td><td align="center" valign="middle"><small><code>irq_clr</code></small></td><td align="center" valign="middle"><small>interrupt clear (write 1)</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x0A8</code></small></td><td align="center" valign="middle"><small><code>irq_sts</code></small></td><td align="center" valign="middle"><small>interrupt status</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x0AC</code></small></td><td align="center" valign="middle"><small><code>irq_set</code></small></td><td align="center" valign="middle"><small>software interrupt test injection (write 1)</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x0F4</code></small></td><td align="center" valign="middle"><small><code>arch_id</code></small></td><td align="center" valign="middle"><small>JEP106 vendor and IP architecture ID</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x0F8</code></small></td><td align="center" valign="middle"><small><code>cap</code></small></td><td align="center" valign="middle"><small>compile-time capability and channels discovery</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x0FC</code></small></td><td align="center" valign="middle"><small><code>version</code></small></td><td align="center" valign="middle"><small>IP revision</small></td></tr>
</table>
</div>

</details>

<hr>

<h3>Usage</h3>

```console
$ ran lint pwm
$ ran test pwm
$ ran export pwm -f rdl
```

<hr>

<h3>License</h3>

Licensed under [MIT](LICENSE-MIT), [Apache-2.0](LICENSE-APACHE), or [MulanPSL-2.0](LICENSE-MULAN).
