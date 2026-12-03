<div align="center">

# MathWorks Modeling Award: QYZYLORDA Flame

**WRO 2026 Future Engineers**

Our LEGO EV3 car already drives with its own algorithms. We used MATLAB and Simulink to model them, check them and find their weak spots.

<img src="https://img.shields.io/badge/MATLAB-R2026b-0076A8?style=for-the-badge" alt="MATLAB">
<img src="https://img.shields.io/badge/Simulink-model-E16737?style=for-the-badge" alt="Simulink">
<img src="https://img.shields.io/badge/Stateflow-chart-1F8A70?style=for-the-badge" alt="Stateflow">

<br><br>

<img src="Simulink/ByFlame_run_A.gif" width="90%" alt="Simulink simulation of the robot passing a red and a green pillar">

<sub>Simulink simulation: the car passes a red pillar on the right and a green pillar on the left, steered by the same logic as our robot program.</sub>

</div>

---

## Contents

1. [The problem](#1-the-problem)
2. [Strategy and software architecture](#2-strategy-and-software-architecture)
3. [MATLAB models and graphs](#3-matlab-models-and-graphs)
4. [Simulink model](#4-simulink-model)
5. [Testing and verification](#5-testing-and-verification)
6. [Code quality and repository](#6-code-quality-and-repository)
7. [Lessons learned](#7-lessons-learned)
8. [Feedback on MathWorks tools](#8-feedback-on-mathworks-tools)


## 1. The problem

Our car is a LEGO MINDSTORMS EV3 with:

- a Pixy2 camera for the red and green pillars
- a gyro sensor
- an ultrasonic sensor on a rotating mount
- two rear drive motors
- one steering motor controlled by PID

The program was first written in EV3-G, then ported to Pybricks MicroPython.

For three seasons all our tuning happened on the field: something went wrong, we changed a number, we drove again. It worked, but we never learned why a value was good, and each test cost us a full run. The same three questions kept coming back:

1. Steering. We tuned the steering PID (Kp = 2.7, Ki = 0.03, Kd = 1) by hand. How close is it to overshooting?
2. Position estimate. Odometry drifts, and sometimes the ultrasonic sensor sees a pillar where the wall should be. Our `ultrasonic()` block mixes the two with a "trust" coefficient. Does that help at all?
3. Pillar avoidance. The car steers around a pillar from where the pillar is in the Pixy2 image. Where does it actually drive, and when can that fail?

So we wrote each system down as equations, rebuilt the robot's logic in MATLAB and Simulink and looked at what the numbers do.

## 2. Strategy and software architecture

```
Pixy2 (x, y) ──► target line ──► aim = 0.5·(target − x) ─┐
Gyro + odometry (X, heading) ──► align() / gyro0() ──────┴─► aim ──► PID_Steering ──► steering motor C
Odometry X + ultrasonic ──► trust fusion ──► X used by Autopilot
```

| Tool | What we used it for |
|---|---|
| MATLAB | step responses and gain sweeps of the steering PID, Monte-Carlo tests of the sensor fusion, power estimate, all graphs |
| Simulink | closed-loop model of the whole steering chain: camera → Autopilot → PID → motor → car |
| Stateflow | the Autopilot decision logic (drive / avoid a red or a green pillar) |
| Simulation Data Inspector | checking the logged signals `aim`, `enc_C` and the active state |

Everything ran in MATLAB Online, which meant nothing had to be installed on the school computers. The parameters come from our robot program, our documentation or our CAD model, and the few values we could not measure are marked in the code as estimates.


## 3. MATLAB models and graphs

The MATLAB models live in [`MATLAB/ByFlame_MathWorks_Model.m`](MATLAB/ByFlame_MathWorks_Model.m), and one command draws every graph:

```matlab
ByFlame_MathWorks_Model      % writes ./ByFlame_results (figures + metrics.csv)
```

### 3.1 Steering PID

`PID_Steering()` was copied from the program line by line, leaky sum `SUM = SUM/1.3 + error` included. We added a first-order model of the steering motor; its 40 ms time constant and the 20 ms loop time are our own estimates. In every test the steering motor gets a step to aim = 40°.

<p align="center"><img src="figures/PID-01_Closed_Loop_Response.png" width="85%" alt="PID-01"></p>

**PID-01 Closed loop response.** Top: the steering motor angle moving to the 40° target. Bottom: the error over the same time.

With our gains the motor gets there in about 240 ms with no steady error, but it overshoots by 16.9 %. On the robot you see this as the wheels swinging past the target angle before they settle.

<p align="center"><img src="figures/PID-02_Kp_Comparison.png" width="85%" alt="PID-02"></p>

**PID-02 Kp comparison.** Kp goes from 1.4 to 4.5 while Ki and Kd stay fixed.

More Kp means a faster rise and more overshoot, from 7 % at Kp = 1.4 up to 25 % at Kp = 4.5. So turning up Kp on its own won't make the steering better.

<p align="center"><img src="figures/PID-03_Ki_Comparison.png" width="85%" alt="PID-03"></p>

**PID-03 Ki comparison.** Here only Ki changes, from 0 to 0.6.

We barely need the integral term. The error reaches zero even with Ki = 0, since the motor itself turns speed into angle, and a bigger Ki just adds overshoot (45 % at Ki = 0.6). Our 0.03 is fine as it is.

<p align="center"><img src="figures/PID-04_Kd_Comparison.png" width="85%" alt="PID-04"></p>

**PID-04 Kd comparison.** Kd from 0 to 8, everything else fixed.

Of the three gains, Kd matters most. With Kd = 2 the overshoot drops to 6.7 % and the settling time to 180 ms; at Kd = 4 there is almost no overshoot left, and past that the response gets slow again. Kd is the gain we will change first on the robot.

<p align="center"><img src="figures/PID-10_Parameter_Map.png" width="85%" alt="PID-10"></p>

**PID-10 Parameter map.** We ran the same test for every pair of Kp and Kd. Colour shows the overshoot on the left and the settling time on the right, and the star marks our current setting.

Our setting is right on the edge of the high-overshoot area. Going up the map (more Kd) keeps the response fast and removes the overshoot, while going right (more Kp) makes it worse. On the field, finding this would have taken us many hours of trial and error.

### 3.2 Odometry and sensor fusion

<p align="center"><img src="figures/SF-01_Odometry_vs_Ultrasonic.png" width="85%" alt="SF-01"></p>

**SF-01 Odometry vs ultrasonic.** Distance to the outer wall in one documented run (6 samples), measured by odometry and by the ultrasonic sensor.

In every sample odometry reads higher than the ultrasonic sensor, and the gap keeps growing. Neither sensor can be trusted alone, so we have to combine them.

<p align="center"><img src="figures/SF-02_Discrepancy.png" width="85%" alt="SF-02"></p>

**SF-02 Discrepancy.** How far apart the two sensors are at each sample, with a straight-line fit.

The gap grows by about 0.08 cm/s, which looks like normal odometry drift and adds up to several centimetres over a 78 s run. We never checked with a ruler, though, so calling the ultrasonic value the correct one is an assumption.

<p align="center"><img src="figures/SF-05_Trust_Coefficient.png" width="85%" alt="SF-05"></p>

**SF-05 Trust coefficient.** We ran the trust update from `ultrasonic()` on a test signal. The top plot is the gap between the sensors; the bottom one is the trust value.

If the sensors agree (gap ≤ 4 cm), trust gets to about 0.9 in under half a second. If they disagree, it halves every cycle and is close to 0 after about 0.1 s, so a pillar in the ultrasonic beam gets thrown out fast. We also found that the slow-recovery branch never does anything, because `rate_recover = 0`.

<p align="center"><img src="figures/SF-07_Fusion_Improvement.png" width="85%" alt="SF-07"></p>

**SF-07 Fusion improvement.** In a simulation we know the true position, so we could measure the error of four estimators over 200 runs of 60 s.

| Estimator | RMSE |
|---|---|
| odometry only | 3.19 cm |
| ultrasonic only | 3.93 cm |
| our trust rule | 3.17 cm |
| 1-D Kalman filter (proposed) | 0.17 cm |

Our trust rule beats odometry alone by very little. When the gate opens it just copies the raw ultrasonic value, noise and all. The Kalman filter does far better, although its number is optimistic since in the simulation it knows the exact noise. Still, weighting the sensors by how uncertain they are works better than switching between them.

<p align="center"><img src="figures/SF-08_Noise_Sensitivity.png" width="85%" alt="SF-08"></p>

**SF-08 Noise sensitivity.** The SF-07 test again, with more ultrasonic noise each time.

Odometry alone stays at about 3 cm whatever the ultrasonic noise is. Ultrasonic alone and our trust rule both get worse as the noise goes up, and at high noise the trust rule ends up worse than plain odometry. At every noise level the Kalman filter has the lowest error. If we ever switched to a cheaper, noisier ultrasonic sensor, our current rule would suffer the most.

### 3.3 Power

<p align="center"><img src="figures/PWR-03_Power_By_Mode.png" width="85%" alt="PWR-03"></p>

**PWR-03 Power by mode.** We multiplied the currents from our documentation by the battery voltage (7.6–8.2 V). These are estimates; we did not measure anything new for this graph.

The robot needs about 7–13 W in normal driving, about 6.5–7 W in the typical case and about 2.3–3.5 W in idle. While making the graph we caught a mistake in our documentation: 7.6 V × 0.855 A is 6.50 W, and we had written 6.33 W.


## 4. Simulink model

<table>
<tr>
<td><b>Model</b></td>
<td><a href="Simulink/ByFlame_Robot.slx"><code>Simulink/ByFlame_Robot.slx</code></a> (R2026b) and <a href="Simulink/ByFlame_Robot_R2022b.slx"><code>ByFlame_Robot_R2022b.slx</code></a> for older releases</td>
</tr>
<tr>
<td><b>Build script</b></td>
<td><a href="Simulink/ByFlame_Simulink.m"><code>Simulink/ByFlame_Simulink.m</code></a> builds the model and the Stateflow chart from scratch, runs it, and saves every picture and animation below</td>
</tr>
<tr>
<td><b>Run it</b></td>
<td>open the <code>.slx</code> and press <b>Run</b>. All parameters are stored in the model workspace.</td>
</tr>
</table>

### 4.1 Model structure

Each block of the model is one function of the steering chain in our program.

<p align="center"><img src="Simulink/SL-01_model_top_level.png" width="100%" alt="Simulink model top level"></p>

| Block | What it does | Source of the numbers |
|---|---|---|
| `Pixy2_Camera` | Pinhole model of the Pixy2. A pillar is a block from its bottom to its top, cut by the image border. It returns the largest block, like `Pixy2_FindLargest`. | camera height 25 cm, tilt 46° and position from our CAD model |
| `Autopilot` | Stateflow chart with the logic of `ultracontroller()`, `Autopilot()`, `Pixy()`, `align()` and `gyro0()` | program constants |
| `PID_Steering` | `PID_Steering()` built from Gain, Sum and Unit Delay blocks, including the leaky sum `SUM/1.3` | Kp 2.7, Ki 0.03, Kd 1 |
| `Steering_Motor_C` | `percent_to_dps()` and a first-order speed lag, integrated to the encoder angle | 40 ms lag is our estimate |
| `Steering_Linkage` | encoder angle → wheel angle, 83 encoder degrees = 70° | the linear mapping is our assumption |
| `Vehicle_Kinematics` | bicycle model: X, Y and heading | wheelbase 9.57 cm from CAD, 25 cm/s |

<table>
<tr>
<td align="center" width="50%"><img src="Simulink/SL-02_PID_Steering.png" alt="PID_Steering"><br><sub><b>PID_Steering</b>: error, Kp, Kd with the previous error, Ki with the leaky sum, limit ±100 %</sub></td>
<td align="center" width="50%"><img src="Simulink/SL-05_vehicle_kinematics.png" alt="Vehicle_Kinematics"><br><sub><b>Vehicle_Kinematics</b>: wheel angle → heading rate → X and Y</sub></td>
</tr>
<tr>
<td align="center"><img src="Simulink/SL-03_steering_motor.png" alt="Steering motor"><br><sub><b>Steering_Motor_C</b>: power → speed → encoder angle</sub></td>
<td align="center"><img src="Simulink/SL-04_steering_linkage.png" alt="Steering linkage"><br><sub><b>Steering_Linkage</b>: encoder angle → wheel angle, limited to 70°</sub></td>
</tr>
</table>

### 4.2 Stateflow: the Autopilot logic

In the program, the steering target comes out of a chain of `if` blocks spread over three functions, and we often couldn't tell which branch was active at a given moment. The chart holds the same logic in two superstates:

- `Drive` (no pillar used): `Lane_Center` runs `align(0, X, 1)`. `Hold_Heading` runs `align(0, 0, 1)` when the car is more than 6 cm towards the outer side.
- `Avoid` (the Pixy2 sees a close pillar): `Red_Pillar` or `Green_Pillar` runs `Pixy(red)`.

The conditions (`seen`, `tooFar`) and the gyro PD (`gyro_aim`) sit inside the chart as MATLAB functions, written exactly as in the program. Since the chart also outputs its active state, the animations can show what state the car is in at any moment.

<p align="center"><img src="Simulink/SL-06_Autopilot_Stateflow.png" width="100%" alt="Autopilot Stateflow chart"></p>

### 4.3 Simulation on the WRO field

The pillars stand on the seats from the WRO 2026 field map: 40 cm and 60 cm from the outer wall, at the start, middle and end of a straight section. We simulated two layouts.

<table>
<tr>
<th width="50%">Layout A: red on the left line, green on the right line</th>
<th width="50%">Layout B: red on the right line</th>
</tr>
<tr>
<td><img src="Simulink/ByFlame_run_A.gif" alt="Layout A animation"></td>
<td><img src="Simulink/ByFlame_run_B.gif" alt="Layout B animation"></td>
</tr>
<tr>
<td>The car passes the red pillar on the right with a 4.6 cm gap and the green one on the left with a 4.3 cm gap. The wheels never turn more than 17°.</td>
<td>To pass on the right, the car has to move out about 20 cm, and in the model it gets about 16 cm. Then the pillar leaves the side of the camera image, the chart switches from <code>Avoid.Red_Pillar</code> to <code>Drive.Lane_Center</code>, <code>align()</code> pulls the car back to the centre, and the body touches the pillar.</td>
</tr>
</table>

In each animation you can see the field from above, the Pixy2 image with both target lines, and the steering signals `aim` and `enc_C`.

<table>
<tr>
<td align="center" width="50%"><img src="Simulink/SL-07_passing_red_pillar.png" alt="Passing the red pillar"><br><sub>Layout A: passing the red pillar</sub></td>
<td align="center" width="50%"><img src="Simulink/SL-08_passing_green_pillar.png" alt="Passing the green pillar"><br><sub>Layout A: passing the green pillar</sub></td>
</tr>
<tr>
<td align="center"><img src="Simulink/SL-09_layout_A_full_run.png" alt="Layout A full run"><br><sub>Layout A: full run</sub></td>
<td align="center"><img src="Simulink/SL-10_layout_B_contact.png" alt="Layout B contact"><br><sub>Layout B: the moment of contact</sub></td>
</tr>
</table>

| Result | Layout A | Layout B |
|---|---|---|
| side of the red pillar (rule: right) | right ✔ | right ✔ |
| smallest gap to the red pillar | 4.6 cm | contact |
| smallest gap to the green pillar | 4.3 cm | – |
| largest wheel angle | 16.8° | 62.4° |
| time with a pillar in the Pixy2 image | 4.68 s | 2.82 s |

Layout B disagrees with our field tests, where 9 of 10 runs were good. Either the real camera keeps the pillar in view longer than our camera model does, or the real car moves out faster than the model. We can check both with the measurements in section 5. Until then, we read layout B as a warning about the right-line case and not as a proven fault.


## 5. Testing and verification

| What | How we checked it | Result |
|---|---|---|
| Odometry constant 9.5495782 deg/cm in the program | computed from the gears 24:8 × 20:28 and the 5.6 cm wheel | 9.5493, 0.003 % difference, so the constant is correct |
| Speed at 20 % | gear model vs measured 0.25 m/s | the model gives 32.7 cm/s. The "1560 deg/s at 100 %" value in our code is a guess and needs a measurement |
| Power table in our documentation | recalculated (PWR-03) | 6.50 W, not 6.33 W. We fixed it |
| Avoidance success, 1/6 vs 1/15 failures | 95 % Wilson intervals | 83 % [44–97] vs 93 % [70–99]. The intervals overlap, so our tests are too few to prove that one avoidance function is better |
| Steering limit | bicycle model, L = 9.57 cm | a 70° wheel angle would mean a 3.5 cm turning radius, which is too small for our car. The gear ratio from the motor to the wheels needs a measurement |

The avoidance, the trust fusion and the PID in the models are the same algorithms that drive the robot. In our last test series it finished 9 of 10 runs at about 26 s per lap, and after we added line-based correction the odometry drift over 3 laps dropped from 10–15 cm to 3–5 cm.

The robot runs Pybricks, so the MATLAB and Simulink models are not deployed on the EV3; we copy the values into the program by hand. For each figure we say whether it comes from our documented test data, a calculation or a simulation.

What we still want to measure, to check the models against the real robot:

1. Log `encoder_read("C")` and `aim` every loop during steering steps.
2. Measure the steering motor angle against the wheel angle with a protractor.
3. Compare the ultrasonic reading with a tape measure from 10 to 90 cm.
4. Put a pillar at 9 known floor positions and record the Pixy2 (x, y) values to calibrate the camera model.
5. Film the robot with layout B and compare it with the simulation.

## 6. Code quality and repository

- One MATLAB file with one function per group of figures, and one Simulink build script.
- No magic numbers inside the functions. Every value is in `params()` or `sl_params()` with a comment saying where it came from.
- `rng(2026)` makes the Monte-Carlo results repeatable.
- Every figure is saved automatically with its ID (PID-xx, SF-xx, PWR-xx, SL-xx).

```
MathWorks/
├── README.md                  ← this file
├── MATLAB/ByFlame_MathWorks_Model.m
├── figures/                   ← MATLAB graphs (PNG)
├── results/metrics.csv
└── Simulink/
    ├── README.md              ← how to open and run the model
    ├── ByFlame_Robot.slx, ByFlame_Robot_R2022b.slx
    ├── ByFlame_Simulink.m
    ├── SL-01 … SL-10 (PNG)
    ├── ByFlame_run_A.gif, ByFlame_run_B.gif
    └── SL_results.txt
```

## 7. Lessons learned

- Modelling found mistakes we didn't know about. An arithmetic error in our documentation, a recovery branch in our code that does nothing, and the fact that 70° can't be the wheel angle all came out of the models.
- We thought 1 failure in 15 against 1 in 6 proved one function was better. The confidence intervals say it doesn't, at least not yet, so now we log every run.
- Changing one number at a time on the robot is slow. The Kp and Kd sweep took a few minutes in MATLAB and would have taken many hours on the field.
- Stateflow made our own logic readable. With all the states and transitions in one picture we could see exactly where the car stops avoiding a pillar, which is the weak point in layout B.

## 8. Feedback on MathWorks tools

We ran into these while working in MATLAB Online:

1. `exportgraphics(..., 'Append', true)` crashed the session. Saving the figures one by one into a single PDF stopped the run with *"Caught unexpected exception of unknown type"* and no stack trace. Separate PNGs worked fine. An error message pointing to the cause would have saved us a lot of time.
2. Dark theme reached the exported figures. In MATLAB Online with the dark theme, figures were saved with black axes, even though we had set `'Color','w'`. We had to add `theme(f,'light')`. An `exportgraphics` option to always export in the light theme would help, since printed reports are almost always white.
3. Files written by the script could not be read back right away. After saving PNGs to MATLAB Drive, `dir` showed the correct sizes, but `fread` returned 0 bytes and `imread` failed in the same session. Either a clear warning or making the file available immediately would solve this.
4. MATLAB Function block in a feedback loop. Our first Autopilot block failed with *"does not fully set the dimensions of output 'aim'"*, although `aim` is always a scalar. The message did not say that the cause was the loop through the camera block. Setting the output size to 1 by hand fixed it. A hint about the loop would have helped.
5. No MP4 from `VideoWriter` in MATLAB Online. The `'MPEG-4'` profile was not available, so the animation was saved as Motion JPEG AVI, about 13 MB for 9 seconds. MP4 support in MATLAB Online would make sharing much easier.
6. Feature request. A simple way to pick points from an image, for example a "digitize curve" app, would have helped us read a curve from our old plot. We had to fit it by hand.
