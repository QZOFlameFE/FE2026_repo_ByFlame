function ByFlame_Simulink(outDir)
% ByFlame_Simulink  Builds and runs the Simulink model of the ByFlame robot.
%
%   ByFlame_Simulink(outDir)
%
% The model follows the robot program block by block:
%   Pixy2_Camera        - where a pillar appears in the Pixy2 image (pinhole camera)
%   Autopilot           - Stateflow chart: Autopilot() / Pixy() / align() / gyro0()
%   PID_Steering        - PID_Steering() from the program, built from Simulink blocks
%   Steering_Motor_C    - motor.run(percent_to_dps(power)) with a speed lag
%   Steering_Linkage    - encoder degrees -> front wheel angle, limited to 70 deg
%   Vehicle_Kinematics  - bicycle model of the car (wheelbase from the CAD model)
%
% Two pillar layouts from the WRO 2026 field map are simulated:
%   A - red pillar on the left line, green pillar on the right line
%   B - red pillar on the right line (the robot has to move out further)
%
% Output (in outDir): ByFlame_Robot.slx, ByFlame_Robot_R2022b.slx, diagram
% images SL-01..SL-06, frames SL-07..SL-10, ByFlame_run_A.gif,
% ByFlame_run_B.gif, videos and SL_results.txt.

if nargin < 1, outDir = fullfile(pwd, 'ByFlame_Simulink'); end
work = fullfile(tempdir, 'ByFlame_SL');
if exist(work, 'dir'), rmdir(work, 's'); end
mkdir(work);

mdl = 'ByFlame_Robot';
P = sl_params();

fprintf('building model ...\n');
build_model(mdl, P);
fprintf('simulating ...\n');
mws = get_param(mdl, 'ModelWorkspace');
P.pillars = P.layoutB; assignin(mws, 'P', P);
DB = collect(sim(mdl), P);
P.pillars = P.layoutA; assignin(mws, 'P', P);
DA = collect(sim(mdl), P);
save_system(mdl, fullfile(work, [mdl '.slx']));
try
    Simulink.exportToVersion(mdl, fullfile(work, [mdl '_R2022b.slx']), 'R2022b');
catch err
    fprintf('  export to R2022b skipped: %s\n', err.message);
end

fprintf('diagram images ...\n');
export_diagrams(mdl, work);

fid = fopen(fullfile(work, 'SL_results.txt'), 'w');
fprintf(fid, 'ByFlame_Robot, %g s, v = %g cm/s, dt = %g s\n', P.T, P.v, P.dt);
PA = P; PA.pillars = P.layoutA; summary(fid, DA, PA, 'A');
PB = P; PB.pillars = P.layoutB; summary(fid, DB, PB, 'B');
fclose(fid);
type(fullfile(work, 'SL_results.txt'));
fprintf('animation ...\n');
animate(DA, PA, work, 'A', {'SL-07_passing_red_pillar', 'SL-08_passing_green_pillar', 'SL-09_layout_A_full_run'});
animate(DB, PB, work, 'B', {'SL-10_layout_B_contact', '', ''});

if ~exist(outDir, 'dir'), mkdir(outDir); end
copyfile(fullfile(work, '*'), outDir);
fprintf('done: %s\n', outDir);
end

% =========================================================================
function P = sl_params()
% Values come from the robot program unless marked otherwise.
P.dt   = 0.020;            % [ASSUMED] main loop period, s
P.T    = 9;                % simulation time, s
% PID_Steering
P.Kp = 2.7; P.Kd = 1; P.Ki = 0.03;   % STEER_KP, STEER_KD, STEER_KI
P.leak = 1.3;              % SUM_Error = old_sum/1.3 + error
P.dps  = 1560/100;         % percent_to_dps(): 100 % = 1560 deg/s
P.tau  = 0.040;            % [ASSUMED] steering motor speed time constant, s
% steering linkage
P.encMax = 83;             % STEER_CENTER_FROM_RIGHT, encoder deg from centre to stop
P.dMax   = 70;             % maximum front wheel angle, deg (measured by the team)
% Autopilot without a pillar: align(0, X, 1) -> gyro0()
P.KPg = 1.4; P.KDg = 3;    % GYRO_KP, GYRO_KD
P.KPc = 1.6;               % CENTER_KP
P.aimMax = 75;             % gyro0 clamps aim to +-75
% Pixy()
P.red   = [-0.27  64];     % x_target = a*y + b, red pillar
P.green = [ 0.27 191];     % x_target = a*y + b, green pillar
P.kpix  = 0.5;             % aim = 0.5*(x_target - x)
% Pixy2 camera
P.W = 256; P.H = 200;      % block x 0..255, y 0..199
P.fov  = [80 55];          % deg
P.h    = 25;               % [CAD] lens height, cm
P.tilt = 46;               % [CAD] camera tilt below horizontal, deg
P.cam  = 11;               % [CAD] camera position, cm ahead of the rear axle
P.limit = 40; P.limitNear = 120;   % initialLimit and the near-wall limit for Pixy y
P.CW = false;              % driving direction: counter-clockwise
% vehicle
P.v  = 25;                 % average speed from the documentation, cm/s
P.L  = 9.57;               % wheelbase from the CAD model, cm
P.bodyW = 11.55;           % body width from the CAD model, cm
P.rRear = 2.77; P.rFront = 1.17;   % wheel radii from the CAD model, cm
P.pillar = 5;              % WRO rules: traffic sign 5 x 5 x 10 cm
P.pillarH = 10;
P.wall = 50;               % WRO rules: lane 100 cm wide, X = 0 is the lane centre
% WRO field map: sign seats 40 and 60 cm from the outer wall (X = -10, +10),
% at the start, middle and end of the straight section (Y = 50, 100, 150).
% columns: X (cm, right +), Y (cm, forward), signature (1 red, 2 green)
P.seatX = [-10 10]; P.seatY = [50 100 150];
P.layoutA = [-10 100 1;
              10 150 2];
P.layoutB = [ 10 100 1];
P.pillars = P.layoutA;
end

% =========================================================================
function build_model(mdl, P)
if bdIsLoaded(mdl), close_system(mdl, 0); end
new_system(mdl);
load_system('simulink');
set_param(mdl, 'Solver', 'FixedStepDiscrete', 'FixedStep', num2str(P.dt), ...
    'StopTime', num2str(P.T), 'ReturnWorkspaceOutputs', 'on', 'SaveTime', 'on');
assignin(get_param(mdl, 'ModelWorkspace'), 'P', P);

% ---- Pixy2 camera ---------------------------------------------------------
mfun([mdl '/Pixy2_Camera'], {
 'function [x, y, sig] = pixy2(pose, P)'
 '% Pinhole model of the Pixy2. pose = [X Y heading], heading in deg,'
 '% clockwise like the gyro. A pillar is a block from its bottom to its top,'
 '% cut by the image border. Returns the largest (closest) block, like'
 '% Pixy2_FindLargest. sig = 0 when no block is in the image.'
 'x = 0; y = 0; sig = 0; best = -1;'
 's = sind(pose(3)); c = cosd(pose(3));'
 'cx = pose(1) + P.cam*s; cy = pose(2) + P.cam*c;'
 'fx = (P.W/2)/tand(P.fov(1)/2); fy = (P.H/2)/tand(P.fov(2)/2);'
 'for k = 1:size(P.pillars, 1)'
 '    dx = P.pillars(k,1) - cx; dy = P.pillars(k,2) - cy;'
 '    lat = dx*c - dy*s; fwd = dx*s + dy*c;'
 '    [ut, vt, okt] = proj(lat, fwd, P.pillarH, P, fx, fy);'
 '    [ub, vb, okb] = proj(lat, fwd, 0, P, fx, fy);'
 '    if okt'
 '        if ~okb, ub = ut; vb = 1e9; end'
 '        lo = max(vt, 0); hi = min(vb, P.H-1);'
 '        xk = round((ut + ub)/2);'
 '        if lo <= hi && xk >= 0 && xk <= P.W-1'
 '            yk = round((lo + hi)/2);'
 '            if yk > best'
 '                best = yk; x = xk; y = yk; sig = P.pillars(k,3);'
 '            end'
 '        end'
 '    end'
 'end'
 ''
 'function [u, v, ok] = proj(lat, fwd, z, P, fx, fy)'
 'dz = z - P.h;'
 'depth = fwd*cosd(P.tilt) - dz*sind(P.tilt);'
 'down  = -fwd*sind(P.tilt) - dz*cosd(P.tilt);'
 'ok = depth > 1; u = 0; v = 0;'
 'if ok'
 '    u = (P.W-1)/2 + fx*lat/depth;'
 '    v = (P.H-1)/2 + fy*down/depth;'
 'end'
 });

% ---- Autopilot (Stateflow) -----------------------------------------------------
autopilot_chart([mdl '/Autopilot']);

% ---- PID_Steering -------------------------------------------------------------
s = [mdl '/PID_Steering'];
add_block('built-in/Subsystem', s);
add_block('built-in/Inport',  [s '/aim']);
add_block('built-in/Inport',  [s '/enc_C']);
add_block('built-in/Sum',     [s '/error'], 'Inputs', '+-');
add_block('built-in/Gain',    [s '/Kp'], 'Gain', 'P.Kp');
add_block('built-in/UnitDelay', [s '/Previous_Error'], 'SampleTime', 'P.dt');
add_block('built-in/Sum',     [s '/error_change'], 'Inputs', '+-');
add_block('built-in/Gain',    [s '/Kd'], 'Gain', 'P.Kd');
add_block('built-in/Sum',     [s '/SUM_Error'], 'Inputs', '++');
add_block('built-in/UnitDelay', [s '/old_sum'], 'SampleTime', 'P.dt');
add_block('built-in/Gain',    [s '/divide_1.3'], 'Gain', '1/P.leak');
add_block('built-in/Gain',    [s '/Ki'], 'Gain', 'P.Ki');
add_block('built-in/Sum',     [s '/power'], 'Inputs', '+++');
add_block('built-in/Saturate', [s '/limit_100'], 'UpperLimit', '100', 'LowerLimit', '-100');
add_block('built-in/Outport', [s '/power_C']);
place(s, {'aim', [30 98 60 112]; 'enc_C', [30 158 60 172]; 'error', [110 95 140 135];
          'Kp', [300 100 340 130]; 'Previous_Error', [200 175 240 205];
          'error_change', [300 170 330 210]; 'Kd', [380 175 420 205];
          'SUM_Error', [200 255 230 295]; 'old_sum', [280 260 320 290];
          'Ki', [380 260 420 290]; 'divide_1.3', [280 320 320 350];
          'power', [480 150 510 230]; 'limit_100', [560 175 600 205];
          'power_C', [650 183 680 197]});
set_param([s '/divide_1.3'], 'Orientation', 'left');
ln(s, 'aim/1', 'error/1', 'aim');
ln(s, 'enc_C/1', 'error/2', 'enc_C');
ln(s, 'error/1', 'Kp/1', 'error');
ln(s, 'error/1', 'Previous_Error/1');
ln(s, 'error/1', 'error_change/1');
ln(s, 'error/1', 'SUM_Error/1');
ln(s, 'Previous_Error/1', 'error_change/2');
ln(s, 'error_change/1', 'Kd/1');
ln(s, 'SUM_Error/1', 'old_sum/1', 'SUM_Error');
ln(s, 'old_sum/1', 'divide_1.3/1', 'old_sum');
ln(s, 'old_sum/1', 'Ki/1');
ln(s, 'divide_1.3/1', 'SUM_Error/2');
ln(s, 'Kp/1', 'power/1');
ln(s, 'Kd/1', 'power/2');
ln(s, 'Ki/1', 'power/3');
ln(s, 'power/1', 'limit_100/1');
ln(s, 'limit_100/1', 'power_C/1', 'power_C');

% ---- Steering motor C -----------------------------------------------------------
s = [mdl '/Steering_Motor_C'];
add_block('built-in/Subsystem', s);
add_block('built-in/Inport',  [s '/power_C']);
add_block('built-in/Gain',    [s '/percent_to_dps'], 'Gain', 'P.dps');
add_block('built-in/DiscreteTransferFcn', [s '/speed_lag'], ...
    'Numerator', '[1-exp(-P.dt/P.tau) 0]', 'Denominator', '[1 -exp(-P.dt/P.tau)]', ...
    'SampleTime', 'P.dt');
add_block('built-in/DiscreteIntegrator', [s '/encoder'], 'SampleTime', 'P.dt', ...
    'InitialCondition', '0');
add_block('built-in/Outport', [s '/enc_C']);
ln(s, 'power_C/1', 'percent_to_dps/1', 'power_C');
ln(s, 'percent_to_dps/1', 'speed_lag/1', 'speed_cmd');
ln(s, 'speed_lag/1', 'encoder/1', 'speed');
ln(s, 'encoder/1', 'enc_C/1', 'enc_C');
arrange(s);

% ---- Steering linkage -------------------------------------------------------------
s = [mdl '/Steering_Linkage'];
add_block('built-in/Subsystem', s);
add_block('built-in/Inport',  [s '/enc_C']);
add_block('built-in/Gain',    [s '/enc_to_wheel'], 'Gain', 'P.dMax/P.encMax');
add_block('built-in/Saturate', [s '/limit_70deg'], 'UpperLimit', 'P.dMax', 'LowerLimit', '-P.dMax');
add_block('built-in/Outport', [s '/wheel_angle']);
ln(s, 'enc_C/1', 'enc_to_wheel/1', 'enc_C');
ln(s, 'enc_to_wheel/1', 'limit_70deg/1');
ln(s, 'limit_70deg/1', 'wheel_angle/1', 'wheel_angle');
arrange(s);

% ---- Vehicle kinematics (bicycle model) ------------------------------------------------
% positive wheel angle turns left, heading is clockwise (gyro sign)
s = [mdl '/Vehicle_Kinematics'];
add_block('built-in/Subsystem', s);
add_block('built-in/Inport',  [s '/wheel_angle']);
add_block('built-in/Gain',    [s '/deg_to_rad'], 'Gain', 'pi/180');
add_block('built-in/Trigonometry', [s '/tan'], 'Operator', 'tan');
add_block('built-in/Gain',    [s '/v_over_L'], 'Gain', '-P.v/P.L*180/pi');
add_block('built-in/DiscreteIntegrator', [s '/heading_int'], 'SampleTime', 'P.dt');
add_block('built-in/Gain',    [s '/deg_to_rad2'], 'Gain', 'pi/180');
add_block('built-in/Trigonometry', [s '/sin'], 'Operator', 'sin');
add_block('built-in/Trigonometry', [s '/cos'], 'Operator', 'cos');
add_block('built-in/Gain',    [s '/v_x'], 'Gain', 'P.v');
add_block('built-in/Gain',    [s '/v_y'], 'Gain', 'P.v');
add_block('built-in/DiscreteIntegrator', [s '/X_int'], 'SampleTime', 'P.dt');
add_block('built-in/DiscreteIntegrator', [s '/Y_int'], 'SampleTime', 'P.dt');
add_block('built-in/Outport', [s '/X']);
add_block('built-in/Outport', [s '/Y']);
add_block('built-in/Outport', [s '/heading']);
place(s, {'wheel_angle', [20 98 50 112]; 'deg_to_rad', [90 90 130 120]; 'tan', [170 90 210 120];
          'v_over_L', [250 90 300 120]; 'heading_int', [340 85 380 125];
          'heading', [720 98 750 112]; 'deg_to_rad2', [420 175 460 205];
          'sin', [500 145 540 175]; 'cos', [500 225 540 255];
          'v_x', [580 145 620 175]; 'v_y', [580 225 620 255];
          'X_int', [640 140 680 180]; 'Y_int', [640 220 680 260];
          'X', [720 153 750 167]; 'Y', [720 233 750 247]});
ln(s, 'wheel_angle/1', 'deg_to_rad/1', 'wheel_angle');
ln(s, 'deg_to_rad/1', 'tan/1');
ln(s, 'tan/1', 'v_over_L/1');
ln(s, 'v_over_L/1', 'heading_int/1', 'yaw_rate');
ln(s, 'heading_int/1', 'heading/1', 'heading');
ln(s, 'heading_int/1', 'deg_to_rad2/1');
ln(s, 'deg_to_rad2/1', 'sin/1');
ln(s, 'deg_to_rad2/1', 'cos/1');
ln(s, 'sin/1', 'v_x/1');
ln(s, 'cos/1', 'v_y/1');
ln(s, 'v_x/1', 'X_int/1', 'dX');
ln(s, 'v_y/1', 'Y_int/1', 'dY');
ln(s, 'X_int/1', 'X/1', 'X');
ln(s, 'Y_int/1', 'Y/1', 'Y');

% ---- top level ----------------------------------------------------------------------------
add_block('built-in/Mux', [mdl '/pose'], 'Inputs', '3', 'DisplayOption', 'bar');
pos = {'Pixy2_Camera', [150 80 270 180]; 'Autopilot', [340 70 470 210];
       'PID_Steering', [530 105 650 165]; 'Steering_Motor_C', [710 105 830 165];
       'Steering_Linkage', [890 105 1000 165]; 'Vehicle_Kinematics', [1070 80 1190 190];
       'pose', [1260 80 1265 190]};
for k = 1:size(pos, 1), set_param([mdl '/' pos{k,1}], 'Position', pos{k,2}); end
ln(mdl, 'Vehicle_Kinematics/1', 'pose/1', 'X');
ln(mdl, 'Vehicle_Kinematics/2', 'pose/2', 'Y');
ln(mdl, 'Vehicle_Kinematics/3', 'pose/3', 'heading');
ln(mdl, 'pose/1', 'Pixy2_Camera/1', 'pose');
ln(mdl, 'pose/1', 'Autopilot/4');
ln(mdl, 'Pixy2_Camera/1', 'Autopilot/1', 'pixy_x');
ln(mdl, 'Pixy2_Camera/2', 'Autopilot/2', 'pixy_y');
ln(mdl, 'Pixy2_Camera/3', 'Autopilot/3', 'signature');
ln(mdl, 'Autopilot/1', 'PID_Steering/1', 'aim');
add_block('built-in/Terminator', [mdl '/mode_out'], 'Position', [520 185 540 205]);
ln(mdl, 'Autopilot/2', 'mode_out/1', 'mode');
ln(mdl, 'PID_Steering/1', 'Steering_Motor_C/1', 'power_C');
ln(mdl, 'Steering_Motor_C/1', 'PID_Steering/2', 'enc_C');
ln(mdl, 'Steering_Motor_C/1', 'Steering_Linkage/1');
ln(mdl, 'Steering_Linkage/1', 'Vehicle_Kinematics/1', 'wheel_angle');
% signals logged for the animation (Simulation Data Inspector shows them too)
logs = {'Vehicle_Kinematics', 1:3; 'Steering_Linkage', 1; 'Autopilot', 1;
        'Steering_Motor_C', 1; 'Pixy2_Camera', 1:3; 'Autopilot', 2};
for k = 1:size(logs, 1)
    ph = get_param([mdl '/' logs{k,1}], 'PortHandles');
    for p = logs{k,2}, set_param(ph.Outport(p), 'DataLogging', 'on'); end
end
set_param(mdl, 'SignalLogging', 'on', 'SignalLoggingName', 'logsout');
end

function autopilot_chart(blk)
% Autopilot(), Pixy(), align() and gyro0() of the program as a Stateflow chart.
%   Drive : no pillar used -> align(0, X, 1)  or align(0, 0, 1) when too far
%   Avoid : PixyBool true  -> Pixy(red) or Pixy(green)
add_block('sflib/Chart', blk);
ch = sfroot().find('-isa', 'Stateflow.Chart', 'Path', blk);
ch.ActionLanguage = 'MATLAB';
sfdata(ch, 'x', 'Input', '1');   sfdata(ch, 'y', 'Input', '1');
sfdata(ch, 'sig', 'Input', '1'); sfdata(ch, 'pose', 'Input', '3');
sfdata(ch, 'aim', 'Output', '1'); sfdata(ch, 'mode', 'Output', '1');
d = sfdata(ch, 'prevGyro', 'Local', '1'); d.Props.InitialValue = '0';
sfdata(ch, 'P', 'Parameter');

sffun(ch, 'pb = seen(py, s, ps, p)', [30 330 230 60], {
 'function pb = seen(py, s, ps, p)'
 '% PixyBool from ultracontroller(): py = Pixy y, s = signature, ps = pose'
 'pb = false;'
 'if py > 10 && s > 0'
 '    if s == 1'
 '        nearWall = ps(1) > 5 && p.CW;'
 '    else'
 '        nearWall = ps(1) < -5 && ~p.CW;'
 '    end'
 '    if ps(2) >= 10 && nearWall, lim = p.limitNear; else, lim = p.limit; end'
 '    pb = py >= lim && py <= 245;'
 'end'});
sffun(ch, 'tf = tooFar(ps, p)', [280 330 200 60], {
 'function tf = tooFar(ps, p)'
 '% too_far in Autopilot(): more than 6 cm to the outer side'
 'if p.CW, tf = ps(1) > 6; else, tf = ps(1) < -6; end'
 'tf = tf && ps(2) >= 10;'});
sffun(ch, '[a, e] = gyro_aim(h, r, prev, p)', [520 330 280 60], {
 'function [a, e] = gyro_aim(h, r, prev, p)'
 '% align(0, r, 1) -> gyro0(error), a PD on the heading h'
 'e = h - min(max(p.KPc*(0 - r), -45), 45);'
 'a = min(max(p.KPg*e + p.KDg*(e - prev), -p.aimMax), p.aimMax);'});

drive = sfstate(ch, 'Drive', [30 40 330 260]);
avoid = sfstate(ch, 'Avoid', [470 40 330 260]);
lane  = sfstate(drive, sprintf(['Lane_Center\nen, du:\n' ...
    '[aim, prevGyro] = gyro_aim(pose(3), pose(1), prevGyro, P);\nmode = 1;']), [50 90 290 75]);
hold_ = sfstate(drive, sprintf(['Hold_Heading\nen, du:\n' ...
    '[aim, prevGyro] = gyro_aim(pose(3), 0, prevGyro, P);\nmode = 2;']), [50 205 290 75]);
red   = sfstate(avoid, sprintf(['Red_Pillar\nen, du:\n' ...
    'aim = (P.red(1)*y + P.red(2) - x)*P.kpix;\nmode = 3;']), [490 90 290 75]);
green = sfstate(avoid, sprintf(['Green_Pillar\nen, du:\n' ...
    'aim = (P.green(1)*y + P.green(2) - x)*P.kpix;\nmode = 4;']), [490 205 290 75]);

sfdefault(ch, drive, []);
t = sfdefault(drive, hold_, '[tooFar(pose, P)]'); try, t.ExecutionOrder = 1; catch, end
sfdefault(drive, lane, []);
t = sfdefault(avoid, green, '[sig == 2]'); try, t.ExecutionOrder = 1; catch, end
sfdefault(avoid, red, []);
sftrans(ch, drive, avoid, '[seen(y, sig, pose, P)]', 2, 10);
sftrans(ch, avoid, drive, '[~seen(y, sig, pose, P)]', 8, 4);
sftrans(drive, lane, hold_, '[tooFar(pose, P)]', 5, 1);
sftrans(drive, hold_, lane, '[~tooFar(pose, P)]', 11, 7);
sftrans(avoid, red, green, '[sig == 2]', 5, 1);
sftrans(avoid, green, red, '[sig == 1]', 11, 7);
end

function d = sfdata(ch, name, scope, sz)
d = Stateflow.Data(ch); d.Name = name; d.Scope = scope;
if nargin > 3, d.Props.Array.Size = sz; d.DataType = 'double'; end
end

function f = sffun(ch, label, pos, code)
f = Stateflow.EMFunction(ch); f.LabelString = label; f.Position = pos;
f.Script = sprintf('%s\n', code{:});
end

function s = sfstate(parent, label, pos)
s = Stateflow.State(parent); s.LabelString = label; s.Position = pos;
end

function t = sfdefault(parent, dest, label)
t = Stateflow.Transition(parent); t.Destination = dest; t.DestinationOClock = 0;
t.SourceEndpoint = t.DestinationEndpoint - [0 25];
t.Midpoint = t.DestinationEndpoint - [0 12];
if ~isempty(label), t.LabelString = label; t.LabelPosition(1:2) = t.SourceEndpoint + [6 -2]; end
end

function t = sftrans(parent, src, dst, label, so, dc)
t = Stateflow.Transition(parent); t.Source = src; t.Destination = dst;
t.SourceOClock = so; t.DestinationOClock = dc; t.LabelString = label; mp = (t.SourceEndpoint + t.DestinationEndpoint)/2; t.Midpoint = mp; t.LabelPosition(1:2) = mp + [6 -14];
end

function mfun(blk, codeLines)
add_block('simulink/User-Defined Functions/MATLAB Function', blk);
ch = sfroot().find('-isa', 'Stateflow.EMChart', 'Path', blk);
ch.Script = sprintf('%s\n', codeLines{:});
d = ch.find('-isa', 'Stateflow.Data', 'Name', 'P');
if ~isempty(d), d.Scope = 'Parameter'; end
o = ch.find('-isa', 'Stateflow.Data', 'Scope', 'Output'); for k = 1:numel(o), o(k).Props.Array.Size = '1'; end
end

function ln(sys, a, b, name)
h = add_line(sys, a, b, 'autorouting', 'on');
if nargin > 3, set_param(h, 'Name', name); end
end

function place(sys, list)
for k = 1:size(list, 1), set_param([sys '/' list{k,1}], 'Position', list{k,2}); end
end

function arrange(sys)
try
    Simulink.BlockDiagram.arrangeSystem(sys);
catch
end
end

% =========================================================================
function export_diagrams(mdl, work)
items = {mdl,                       'SL-01_model_top_level'
         [mdl '/PID_Steering'],     'SL-02_PID_Steering'
         [mdl '/Steering_Motor_C'], 'SL-03_steering_motor'
         [mdl '/Steering_Linkage'], 'SL-04_steering_linkage'
         [mdl '/Vehicle_Kinematics'], 'SL-05_vehicle_kinematics'
         [mdl '/Autopilot'],        'SL-06_Autopilot_Stateflow'};
for k = 1:size(items, 1)
    f = fullfile(work, [items{k,2} '.png']);
    try
        if endsWith(items{k,1}, 'Autopilot'), sfprint(items{k,1}, 'png', f); else, print(['-s' items{k,1}], '-dpng', '-r200', f); end
    catch
        print(['-s' items{k,1}], '-dpng', f);
    end
    fprintf('  %s\n', items{k,2});
end
end

% =========================================================================
function D = collect(out, P)
names  = {'X', 'Y', 'heading', 'wheel_angle', 'aim', 'enc_C', 'pixy_x', 'pixy_y', 'signature', 'mode'};
fields = {'X', 'Y', 'heading', 'wheel', 'aim', 'enc', 'x', 'y', 'sig', 'mode'};
for k = 1:numel(names)
    v = out.logsout.getElement(names{k}).Values;
    D.(fields{k}) = double(v.Data(:));
end
D.t = v.Time(:);
n = min(structfun(@numel, D));
D = structfun(@(q) q(1:n), D, 'UniformOutput', false);
end

function summary(fid, D, P, tag)
fprintf(fid, '\nlayout %s\n', tag);
names = {'red', 'green'}; need = {'right', 'left'};
for k = 1:size(P.pillars, 1)
    g = body_gap(D, P, P.pillars(k,1), P.pillars(k,2));
    [~, i] = min(abs(D.Y - P.pillars(k,2)));
    if D.X(i) > P.pillars(k,1), side = 'right'; else, side = 'left'; end
    fprintf(fid, '  %s pillar at X = %+g, Y = %g: passed on the %s (rule: %s), smallest gap %.1f cm', ...
        names{P.pillars(k,3)}, P.pillars(k,1), P.pillars(k,2), side, need{P.pillars(k,3)}, g);
    if g <= 0, fprintf(fid, '  -> CONTACT'); end
    fprintf(fid, '\n');
end
fprintf(fid, '  max |X| %.1f cm (wall at %g cm minus half body %.1f cm)\n', max(abs(D.X)), P.wall, P.bodyW/2);
fprintf(fid, '  max |wheel angle| %.1f deg, max |aim| %.1f deg\n', max(abs(D.wheel)), max(abs(D.aim)));
fprintf(fid, '  pillar seen by Pixy for %.2f s\n', sum(D.sig > 0) * P.dt);
end

function g = body_gap(D, P, px, py)
% smallest distance between the body rectangle and the pillar square edge
g = inf;
for i = 1:numel(D.t)
    s = sind(D.heading(i)); c = cosd(D.heading(i));
    dx = px - D.X(i); dy = py - D.Y(i);
    lat = dx*c - dy*s; fwd = dx*s + dy*c;
    ex = max(abs(lat) - P.bodyW/2, 0);
    ey = max([-P.rRear - fwd, fwd - (P.L + P.rFront), 0]);
    g = min(g, hypot(ex, ey) - P.pillar/2);
end
end

% =========================================================================
function animate(D, P, work, tag, keyName)
red = [0.85 0.15 0.15]; green = [0.10 0.60 0.25]; blue = [0.10 0.35 0.75];
modeNames = {'Drive.Lane_Center', 'Drive.Hold_Heading', 'Avoid.Red_Pillar', 'Avoid.Green_Pillar'};
f = figure('Color', 'w', 'WindowStyle', 'normal', 'Position', [20 20 1100 620]);
try, theme(f, 'light'); catch, end

% top view: forward is to the right, the robot's right side is down
ax1 = axes(f, 'Position', [0.05 0.53 0.91 0.40]); hold(ax1, 'on'); box(ax1, 'on');
axis(ax1, 'equal'); xlim(ax1, [-15 max(D.Y) + 15]); ylim(ax1, [-P.wall-3 P.wall+3]);
xlabel(ax1, 'Y, cm (forward)'); ylabel(ax1, 'X, cm (left +)');
title(ax1, sprintf('Top view, layout %s', tag));
plot(ax1, [-15 max(D.Y) + 15], [0 0], ':', 'Color', [0.6 0.6 0.6]);
plot(ax1, [-15 max(D.Y) + 15], [1 1]*P.wall, 'k-', 'LineWidth', 3);
plot(ax1, [-15 max(D.Y) + 15], -[1 1]*P.wall, 'k-', 'LineWidth', 3);
for sx = P.seatX
    for sy = P.seatY
        rectangle(ax1, 'Position', [sy-2.5, -sx-2.5, 5, 5], 'EdgeColor', [0.7 0.7 0.7]);
    end
end
for k = 1:size(P.pillars, 1)
    c = red; if P.pillars(k,3) == 2, c = green; end
    h = P.pillar/2;
    rectangle(ax1, 'Position', [P.pillars(k,2)-h, -P.pillars(k,1)-h, 2*h, 2*h], ...
        'FaceColor', c, 'EdgeColor', 'k');
end
trail = plot(ax1, NaN, NaN, '-', 'Color', blue, 'LineWidth', 1.2);
body  = patch(ax1, NaN, NaN, [0.25 0.25 0.25], 'FaceAlpha', 0.35, 'EdgeColor', 'k');
wheel = plot(ax1, NaN, NaN, 'k-', 'LineWidth', 3);
info  = text(ax1, -12, 33, '', 'FontSize', 10, 'VerticalAlignment', 'top', 'Interpreter', 'none');

% Pixy2 image
ax2 = axes(f, 'Position', [0.06 0.07 0.26 0.36]); hold(ax2, 'on'); box(ax2, 'on');
set(ax2, 'YDir', 'reverse', 'Color', [0.96 0.96 0.96]);
xlim(ax2, [0 P.W-1]); ylim(ax2, [0 P.H-1]);
yy = 0:P.H-1;
plot(ax2, P.red(1)*yy + P.red(2), yy, '--', 'Color', red);
plot(ax2, P.green(1)*yy + P.green(2), yy, '--', 'Color', green);
xlabel(ax2, 'x, px'); ylabel(ax2, 'y, px'); title(ax2, 'Pixy2 image and target lines');
blk = plot(ax2, NaN, NaN, 's', 'MarkerSize', 12, 'LineWidth', 2);
tgt = plot(ax2, NaN, NaN, 'kx', 'MarkerSize', 10, 'LineWidth', 2);

% steering signals
ax3 = axes(f, 'Position', [0.42 0.07 0.54 0.36]); hold(ax3, 'on'); box(ax3, 'on'); grid(ax3, 'on');
plot(ax3, D.t, D.aim, '-', 'Color', [0.75 0.75 0.75]);
plot(ax3, D.t, D.enc, '-', 'Color', [0.80 0.85 0.95]);
pa = plot(ax3, NaN, NaN, '-', 'Color', [0.85 0.45 0.10], 'LineWidth', 1.5);
pe = plot(ax3, NaN, NaN, '-', 'Color', blue, 'LineWidth', 1.5);
cur = plot(ax3, [0 0], [-80 80], 'k:');
xlim(ax3, [0 D.t(end)]); ylim(ax3, [-1 1] * max(10, ceil(max(abs([D.aim; D.enc])) / 10) * 10));
xlabel(ax3, 't, s'); ylabel(ax3, 'deg');
legend(ax3, [pa pe], {'aim', 'encoder C'}, 'Location', 'northeast');
title(ax3, 'Steering: aim and encoder of motor C');

% body outline in robot frame: [right, forward], origin at the rear axle
bx = [-1 1 1 -1] * P.bodyW/2;
by = [-P.rRear -P.rRear P.L + P.rFront P.L + P.rFront];

gifFile = fullfile(work, ['ByFlame_run_' tag '.gif']);
vw = [];
try
    vw = VideoWriter(fullfile(work, ['ByFlame_run_' tag]), 'MPEG-4');
catch
    try, vw = VideoWriter(fullfile(work, ['ByFlame_run_' tag]), 'Motion JPEG AVI'); catch, end
end
if ~isempty(vw), vw.FrameRate = 1/(4*P.dt); vw.Quality = 95; open(vw); end

keyT = [find(D.Y >= P.pillars(1,2), 1), find(D.Y >= P.pillars(end,2), 1), numel(D.t)];
frames = unique([1:4:numel(D.t), keyT]);
first = true;
for i = frames
    s = sind(D.heading(i)); c = cosd(D.heading(i));
    [wx, wy] = to_world(bx, by, D.X(i), D.Y(i), s, c);
    set(body, 'XData', wy, 'YData', -wx);
    % front wheel direction (positive angle = left)
    a = D.heading(i) - D.wheel(i);
    [fx, fy] = to_world(0, P.L, D.X(i), D.Y(i), s, c);
    set(wheel, 'XData', fy + [-1 1]*3*cosd(a), 'YData', -(fx + [-1 1]*3*sind(a)));
    set(trail, 'XData', D.Y(1:i), 'YData', -D.X(1:i));
    set(info, 'String', sprintf('t = %.2f s   wheel = %+.1f%c   heading = %+.1f%c   state: %s', ...
        D.t(i), D.wheel(i), char(176), D.heading(i), char(176), modeNames{max(1, D.mode(i))}));
    if D.sig(i) > 0
        col = red; tl = P.red; if D.sig(i) == 2, col = green; tl = P.green; end
        set(blk, 'XData', D.x(i), 'YData', D.y(i), 'Color', col);
        set(tgt, 'XData', tl(1)*D.y(i) + tl(2), 'YData', D.y(i));
    else
        set([blk tgt], 'XData', NaN, 'YData', NaN);
    end
    set(pa, 'XData', D.t(1:i), 'YData', D.aim(1:i));
    set(pe, 'XData', D.t(1:i), 'YData', D.enc(1:i));
    set(cur, 'XData', D.t(i) * [1 1]);
    drawnow;
    im = frame2im(getframe(f));
    im = im(1:2*floor(size(im,1)/2), 1:2*floor(size(im,2)/2), :);   % even size for video
    [A, map] = rgb2ind(im, 128);
    if first
        imwrite(A, map, gifFile, 'gif', 'LoopCount', Inf, 'DelayTime', 4*P.dt);
        first = false;
    else
        imwrite(A, map, gifFile, 'gif', 'WriteMode', 'append', 'DelayTime', 4*P.dt);
    end
    if ~isempty(vw), writeVideo(vw, im); end
    k = find(keyT == i, 1);
    if ~isempty(k) && ~isempty(keyName{k}), imwrite(im, fullfile(work, [keyName{k} '.png'])); end
end
if ~isempty(vw), close(vw); end
close(f);
end

function [wx, wy] = to_world(r, fwd, X, Y, s, c)
wx = X + r*c + fwd*s;
wy = Y - r*s + fwd*c;
end
