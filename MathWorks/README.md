# MathWorks Modeling Award: QYZYLORDA Flame (ByFlame)

**WRO 2026 Future Engineers.** We used MATLAB to model, check and question the algorithms that already run on our LEGO EV3 self-driving car.

---

## 1. The problem

Our car is a LEGO MINDSTORMS EV3 with these parts:

- a Pixy2 camera for the red and green pillars
- a gyro sensor
- an ultrasonic sensor on a rotating mount
- two rear drive motors
- one steering motor controlled by PID

The program was first written in EV3-G. Later we ported it to Pybricks MicroPython (`main.py`).

For three seasons we tuned the robot only on the field. When something went wrong, we changed a number and drove again. This works, but it doesn't tell you *why* a value works, and every test costs a full run. Three questions kept coming back:

1. **Obstacle avoidance.** Our documentation has two ways to turn a Pixy2 detection into a steering target: a linear function and a quadratic function. In our test runs the quadratic one failed less often (about 1 in 15 instead of 1 in 6). We never knew why, or whether that difference is real.
2. **Position estimate.** Odometry drifts, and the ultrasonic sensor sometimes sees a pillar instead of the wall. Our `ultrasonic()` block mixes the two with a "trust" coefficient. We had never looked at how that coefficient behaves over time.
3. **Steering.** The steering PID (Kp = 2.7, Ki = 0.03, Kd = 1) was tuned by hand. We didn't know how close it is to overshooting, or how it depends on the loop time.

So the goal of this part of the project was to describe each of these systems with equations, reproduce the robot's own logic in MATLAB, and find out what the numbers actually do.

## 2. Strategy and software architecture

```
Pixy2 (x, y)  ──►  avoidance function  ──►  target x  ──►  aim = 0.5·(target − x)
Gyro + encoders ─►  odometry (X, Y)  ─┐
Ultrasonic ──────►  X_ultra ──────────┴─►  trust fusion  ──►  X used by Autopilot
aim ──►  PID_Steering (Kp, Ki, Kd)  ──►  steering motor C
```

All model parameters live in one function, `params()`, and each value has a tag that says where it came from:

| Tag | Source |
|---|---|
| [CODE] | `main.py` on the robot |
| [DOC] | our main documentation and `tests.md` |
| [CAD] | measured from our 3D model `FLAME_Pixy_Assembled.stl` (wheelbase 9.57 cm, rear wheel r = 2.77 cm) |
| [DIGITIZED] | read from the quadratic plot in `schemes/` |
| [ASSUMED] | value we still have to measure |

**Why MATLAB.** We needed four things, and MATLAB had all of them in one place:

- `polyfit` to reproduce and fit our avoidance functions
- matrix code for the camera model
- fast loops for Monte-Carlo tests of the sensor fusion
- clean plots to show the judges

We worked in **MATLAB Online**, so we did not need any installation on the school computers. This year we used base MATLAB only, with no extra toolboxes, so anyone can run the script.

## 3. Modeling

A short explanation and conclusion for every graph is in [GRAPH_EXPLANATIONS.md](GRAPH_EXPLANATIONS.md).

All models are in [`MATLAB/ByFlame_MathWorks_Model.m`](MATLAB/ByFlame_MathWorks_Model.m). Run it with:

```matlab
ByFlame_MathWorks_Model          % writes ./ByFlame_results (25 figures + metrics.csv)
```

### 3.1 Obstacle avoidance

We reproduced the linear model from our documentation from the two Pixy2 points (33, 167) and (73, 72). The result is exactly y = −2.375x + 245.375 (OA-01).

The quadratic model was not written down anywhere, only drawn. We read the curve out of the image and fitted it: y = −0.0199x² − 0.1831x + 195.90, with an RMS error of 0.8 px (OA-02).

To compare the functions in centimetres instead of pixels, we built a **pinhole camera model** of the Pixy2:

- height 22 cm
- tilt 40°
- field of view 80° × 55°

The model projects each target pixel back onto the floor (OA-03).

![OA-03](figures/OA-03_Linear_vs_Quadratic.png)

**What we learned.** A straight line in the camera image is also a straight line on the floor. So the linear function makes the robot head along one fixed straight path past the pillar. The quadratic function bends: it keeps the robot close while the pillar is far, then pushes it out when the pillar gets near (OA-04).

The bend has a price, though:

- In the last ~8 cm, the kinematic steering angle needed for the quadratic path goes above our 70° limit (OA-05, OA-06).
- The path length is almost the same: 21.5 cm against 21.5 cm (OA-07).

So the benefit of the quadratic function is *where* the robot is near the pillar, not how far it drives.

![OA-06](figures/OA-06_Steering_Demand.png)

The sensitivity study (OA-10) showed what we had most wrong in our heads. The **camera height** and the **assumed height of the pillar centre** move the computed path the most, about ±1.3 cm each. A ±5 px error in the Pixy y value moves it only about ±0.3 cm. So mounting the camera precisely matters more than better colour tuning.

### 3.2 Odometry and sensor fusion

From the run in our documentation we plotted odometry against ultrasonic (SF-01). The two disagree more and more over time, at about **0.08 cm/s** (SF-02).

We transcribed the trust update from `ultrasonic()` line by line:

- `rate_up = 0.1`
- `ratedown = 0.5`
- `deltathreshold = 4`

Then we ran it on a test signal (SF-05). The coefficient climbs to 1 in less than a second when both sensors agree. It drops to 0 within a few cycles when they disagree by more than 4 cm. Because `rate_recover = 0`, the "slow recovery" branch in our code never does anything.

![SF-05](figures/SF-05_Trust_Coefficient.png)

Next we built a simulation where the true position is known. It has odometry drift, ultrasonic noise, and short bursts where a pillar enters the ultrasonic beam. We compared four estimators over 200 runs of 60 s (SF-06, SF-07, SF-08):

| Estimator | RMSE |
|---|---|
| odometry only | 3.19 cm |
| ultrasonic only | 3.93 cm |
| our trust rule | 3.17 cm |
| 1-D Kalman filter (proposed) | 0.17 cm |

Our trust rule is only slightly better than odometry alone. The reason is that when the gate opens, it copies the raw ultrasonic value directly, and that value is noisy.

The Kalman number is too optimistic, because in the simulation the filter knows the exact noise levels. Even so, it shows that weighting by uncertainty would help more than switching between sensors. This is a proposal. It is not on the robot yet.

### 3.3 Steering PID

We copied `PID_Steering()` exactly, including the leaky integral `SUM = SUM/1.3 + error`, and added a first-order model of the steering motor. With our gains, a 40° step gives:

- **16.9 % overshoot**
- **240 ms settling time**
- no steady-state error

(PID-01.) The Kp–Kd map (PID-10) shows that our setting sits on the edge of the overshoot area. In the model, raising Kd to 2 cuts the overshoot to 6.7 % and the settling time to 180 ms, and Kd = 3 gives 1.4 % and 100 ms. We still have to try this on the real robot.

The code does not divide Kd or Ki by the loop time, so the same gains behave differently when a loop takes longer (PID-08). That explains why the robot steered differently after we added more code to the loop.

![PID-01](figures/PID-01_Closed_Loop_Response.png)

## 4. Testing and verification

| What | How we checked it | Result |
|---|---|---|
| Linear model | reproduced from documentation points | exact match |
| Quadratic model | fitted to the documentation plot | RMS 0.8 px |
| Odometry constant 9.5495782 deg/cm in `main.py` | computed from gears 24:8 × 20:28 and the 5.6 cm wheel | 9.5493, 0.003 % difference, so the code constant is correct |
| Speed at 20 % | gear model vs measured 0.25 m/s | model gives 32.7 cm/s. The "1560 deg/s at 100 %" value in our code is a guess and needs a measurement |
| Power table in our documentation | recalculated | 7.6 V × 0.855 A = 6.50 W, not 6.33 W as written. We fixed it |
| Avoidance success, 1/6 vs 1/15 | 95 % Wilson intervals (OA-08) | 83 % [44–97] vs 93 % [70–99]. The intervals overlap, so our tests are too few to prove the quadratic function is better |
| Steering limit | bicycle model, L = 9.57 cm (VD-01) | a 70° *wheel* angle would mean a 3.5 cm turning radius, which is impossible for our car. So 70° is the motor encoder angle, and we need the gear ratio to the wheels |

**On-robot testing.** The algorithms in the models are the ones that drive the robot: the linear avoidance, the trust fusion, and the PID. In our last test series the robot completed 9 of 10 runs at about 26 s per lap. Odometry drift over 3 laps went from 10–15 cm down to 3–5 cm after we added line-based correction.

The MATLAB models themselves are not deployed on the EV3. In the text we say for each figure whether it comes from our documented test data, from a calculation, or from a simulation. None of them is a new robot measurement.

**Next measurements**, so that the simulated figures can be checked against the real robot:

1. Log `encoder_read("C")` and `aim` every loop during steering steps.
2. Measure the steering motor angle against the wheel angle with a protractor.
3. Compare the ultrasonic reading with a tape measure from 10 to 90 cm.
4. Put a pillar at 9 known floor positions and record the Pixy2 (x, y) values, to calibrate the camera model.

## 5. Code quality

- One documented file with one function per figure group: `oa_figures`, `sf_figures`, `pid_figures`, `vd_pwr_figures`.
- No magic numbers inside the functions. Everything is in `params()` with a source tag.
- `rng(2026)` makes the Monte-Carlo results repeatable.
- Every figure is saved automatically as a PNG with its ID (OA-xx, SF-xx, PID-xx, VD-xx, PWR-xx), and the key numbers go to `metrics.csv`.

```
MathWorks_Modeling_Award/
├── MATHWORKS_README.md        ← this file
├── MATLAB/ByFlame_MathWorks_Model.m
├── figures/                   ← 25 PNG figures
├── results/metrics.csv
└── Simulink/
    ├── ByFlame_Robot.slx, ByFlame_Robot_R2022b.slx
    ├── ByFlame_Simulink.m     ← builds, runs and exports the model
    ├── SL-01 … SL-10 PNG      ← model diagrams, Stateflow chart, key frames
    ├── ByFlame_run_A.gif, ByFlame_run_B.gif
    └── SL_results.txt
```

### Simulink model

**Model:** [`Simulink/ByFlame_Robot.slx`](Simulink/ByFlame_Robot.slx) (R2026b), plus a copy for older releases in [`Simulink/ByFlame_Robot_R2022b.slx`](Simulink/ByFlame_Robot_R2022b.slx). The script `Simulink/ByFlame_Simulink.m` builds the model and the Stateflow chart from scratch, runs it and saves every picture and animation below. All parameters live in the model workspace, so the `.slx` also runs on its own.

![Simulink model](Simulink/SL-01_model_top_level.png)

The model is the steering chain of our program, one block per function:

| Block | What it does | Source of the numbers |
|---|---|---|
| `Pixy2_Camera` | Pinhole model of the Pixy2. A pillar is a block from its bottom to its top, cut by the image border. It returns the largest block, like `Pixy2_FindLargest` | camera height 25 cm, tilt 46° and position from our CAD model |
| `Autopilot` | **Stateflow chart** with the logic of `ultracontroller()` + `Autopilot()` + `Pixy()` + `align()` + `gyro0()` | program constants |
| `PID_Steering` | `PID_Steering()` built from Gain, Sum and Unit Delay blocks, including the leaky sum `SUM/1.3` | Kp 2.7, Ki 0.03, Kd 1 |
| `Steering_Motor_C` | `percent_to_dps()` and a first-order speed lag, integrated to the encoder angle | 40 ms lag is our estimate |
| `Steering_Linkage` | encoder angle → wheel angle, 83 encoder degrees = 70° | linear mapping is our assumption (see VD-01) |
| `Vehicle_Kinematics` | bicycle model, x/y/heading | wheelbase 9.57 cm from CAD, 25 cm/s |

![PID_Steering subsystem](Simulink/SL-02_PID_Steering.png)

**Why Stateflow.** In the program the steering target comes from a chain of `if` blocks spread over three functions, and it was hard to see which branch is active at a given moment. In the chart the same logic has two superstates:

- `Drive` (no pillar used): `Lane_Center` runs `align(0, X, 1)`, and `Hold_Heading` runs `align(0, 0, 1)` when the car is more than 6 cm towards the outer side.
- `Avoid` (PixyBool is true): `Red_Pillar` or `Green_Pillar` runs `Pixy(red)`.

The conditions (`seen`, `tooFar`) and the gyro PD (`gyro_aim`) are MATLAB functions inside the chart, written exactly as in the program. The chart also outputs the active state, so the animation shows which state the car is in at every moment.

![Autopilot Stateflow chart](Simulink/SL-06_Autopilot_Stateflow.png)

We placed the pillars on the seats from the WRO 2026 field map (40 cm and 60 cm from the outer wall, at the start, middle and end of a straight section) and simulated two layouts:

- **Layout A**: red pillar on the left line, green pillar on the right line. The robot passes the red pillar on the right with a **4.6 cm** gap and the green one on the left with a **4.3 cm** gap. The wheels never turn more than 17°.
- **Layout B**: red pillar on the right line. To pass it on the right, the robot has to move out about 20 cm. In the model it gets about 16 cm. Then the pillar leaves the side of the camera image, the chart switches from `Avoid.Red_Pillar` to `Drive.Lane_Center`, `align()` pulls the car back to the lane centre, and the body **touches the pillar**.

| Layout A | Layout B |
|---|---|
| ![Layout A](Simulink/ByFlame_run_A.gif) | ![Layout B](Simulink/ByFlame_run_B.gif) |

Layout B does not match our field tests (9 of 10 good runs). So either the real camera sees the pillar for longer than our camera model, or the car moves out faster than the model says. Both can be checked with the measurements listed in section 4 (pillar at known positions, steering angle with a protractor). Until then we treat layout B as a warning about the right-line case, not as a proven fault.

## 6. Lessons learned

- **Modelling found mistakes we didn't know we had.** It caught an arithmetic error in our own documentation. It showed that a recovery branch in our code does nothing. It showed that 70° cannot be a wheel angle.
- **Small test numbers can fool you.** We believed 1/15 vs 1/6 proved the quadratic function was better. With confidence intervals, it doesn't prove it yet. We now log every run.
- **Changing one number at a time on the robot is slow.** Sweeping Kp and Kd in MATLAB took a few minutes. On the field it would take many hours.

## 7. Feedback on MathWorks tools

These are problems we actually ran into while working in MATLAB Online:

1. **`exportgraphics(..., 'Append', true)` crashed the session.** Saving the figures one by one into a single PDF stopped the run with *"Caught unexpected exception of unknown type"* and no stack trace. Saving them as separate PNGs worked. A normal error message pointing to the cause would have saved us a lot of time.
2. **Dark theme reached the exported figures.** In MATLAB Online with the dark theme, invisible figures were saved with black axes, even though we had set `'Color','w'`. We had to add `theme(f,'light')`. It would help if `exportgraphics` had an option to always export in the light theme, since printed reports are almost always white.
3. **Files written by the script could not be read back right away.** After saving PNGs to MATLAB Drive, `dir` showed the correct sizes, but `fread` returned 0 bytes and `imread` failed in the same session. Because of that, a `zip` made right after contained empty files. Either a clear warning or making the file available immediately would solve this.
4. **MATLAB Function block in a feedback loop.** Our `Autopilot` block failed with *"does not fully set the dimensions of output 'aim'"*, although `aim` is always a scalar. The message did not say that the cause was the loop through the camera block. Setting the output size to 1 by hand fixed it. A hint pointing to the loop would help.
5. **No MP4 from `VideoWriter` in MATLAB Online.** The `'MPEG-4'` profile was not available, so the animation was saved as Motion JPEG AVI, about 13 MB for 9 seconds. MP4 support in MATLAB Online would make sharing much easier.
6. **Feature request.** A simple way to pick points from an image, for example a "digitize curve" app, would have helped us read the quadratic curve from our old plot. We had to fit it by hand.

