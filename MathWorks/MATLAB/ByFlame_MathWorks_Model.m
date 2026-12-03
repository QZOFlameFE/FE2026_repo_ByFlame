function ByFlame_MathWorks_Model(outDir)
%BYFLAME_MATHWORKS_MODEL  Models and figures for the ByFlame WRO 2026 EV3 + Pixy2 robot.
%
%   ByFlame_MathWorks_Model()          writes everything to ./ByFlame_results
%   ByFlame_MathWorks_Model(outDir)    writes everything to outDir
%
%   Every number comes from one of these sources (tag in params()):
%     [CODE]      main.py (Pybricks port of run2026.ev3)
%     [DOC]       GitHub documentation / tests.md of FE2026_repo_ByFlame
%     [USER]      stated by the team
%     [CAD]       measured from FLAME_Pixy_Assembled.stl
%     [DIGITIZED] read from a picture in the repository
%     [ASSUMED]   provisional, needs a measurement (see Documentation)
%   No figure in this file shows data measured on the robot by us.
%
%   Needs: MATLAB (base) only. Simulink is NOT required here.

if nargin < 1, outDir = fullfile(pwd, 'ByFlame_results'); end
figDir = fullfile(outDir, 'Figures'); tabDir = fullfile(outDir, 'Tables');
if ~exist(figDir, 'dir'), mkdir(figDir); end
if ~exist(tabDir, 'dir'), mkdir(tabDir); end
P = params();
set(0, 'DefaultAxesFontSize', 11, 'DefaultLineLineWidth', 1.6);
rng(2026);                                   % reproducible Monte-Carlo
setappdata(0, 'ByFlameFigDir', figDir);
M = struct();                                % metrics collected for tables

F = {};                                      % {name, handle}
F = [F; oa_figures(P, M)];
[Fs, M] = sf_figures(P, M);  F = [F; Fs];
[Fp, M] = pid_figures(P, M); F = [F; Fp];
[Fv, M] = vd_pwr_figures(P, M); F = [F; Fv];

write_metrics(M, fullfile(tabDir, 'metrics.csv'));
fprintf('Done: %d figures -> %s\n', size(F, 1), outDir);
end

% =====================================================================
%  PARAMETERS (one place, every value tagged)
% =====================================================================
function P = params()
% --- Pixy2 camera -------------------------------------------------------
P.pixy.W = 256;  P.pixy.H = 200;             % [CODE] block x 0..255, y 0..199
P.pixy.fov = [80 55];                        % [DOC]    Pixy v2.1 horizontal/vertical deg
P.pixy.h = 22;                               % [DOC]    lens height, cm
P.pixy.alpha = 40;                           % [DOC]    tilt used in the coverage formula, deg
P.pixy.zc = 5;                               % [ASSUMED] pillar centre height, cm (WRO pillar 10 cm tall)
% --- avoidance functions ------------------------------------------------
P.prog.red   = [-0.27  64];                  % [CODE] x_target = a*y + b (red pillar)
P.prog.green = [ 0.27 191];                  % [CODE] x_target = a*y + b (green pillar)
P.prog.kpix  = 0.5;                          % [CODE] aim = 0.5*(x_target - x)
P.readme.pts = [33 167; 73 72];              % [DOC]    (x,y) Pixy coordinates, two robot positions
P.quad.coef  = [-0.0199056 -0.183096 195.9045];   % [DIGITIZED] y = a x^2 + b x + c (quadratic function.png)
P.quad.pts   = [33.1 168.1; 43.1 151.0; 74.1 73.1]; % [DIGITIZED] three dots of quadratic function.png
% --- geometry -------------------------------------------------------------
P.geom.L = 9.57;                             % [CAD] wheelbase, cm (axle-to-axle)
P.geom.W = 11.55;                            % [CAD] body width, cm
P.geom.pillar = 5;                           % [ASSUMED] pillar footprint, cm
P.geom.wheelR = 2.8; P.geom.gear = (24/8)*(20/28); % [DOC]    rear wheel radius cm, motor:wheel ratio
P.geom.cm2deg = 9.5495782;                   % [CODE] motor degrees per cm
% --- steering loop (PID_Steering in main.py) -------------------------------
P.pid.Kp = 2.7; P.pid.Kd = 1; P.pid.Ki = 0.03; % [CODE]/[USER]
P.pid.leak = 1.3;                            % [CODE] SUM_Error = old/1.3 + error
P.pid.dpsPerPct = 1560/100;                  % [CODE] SPEED_DPS = 1560 (itself an estimate in the code)
P.pid.aimClamp = 75;                         % [CODE] gyro0 clamps aim to +-75
P.pid.maxAngle = 70;                         % [USER] maximum steering, deg
P.pid.encRight = 83;                         % [CODE] centre-to-right stop in encoder deg
P.pid.dt  = 0.020;                           % [ASSUMED] loop period, s (printed by the program as 'cikl')
P.pid.tau = 0.040;                           % [ASSUMED] steering motor speed time constant, s
% --- driving ---------------------------------------------------------------
P.drive.vReadme = 25;                        % [DOC]    0.25 m/s average, cm/s
P.drive.speedPct = 20;                       % [CODE]/[DOC]    rear motors 20 %
% --- sensor fusion ----------------------------------------------------------
P.sf.t   = (10:10:60)';                      % [DOC]    s
P.sf.odo = [42 57 47 53 48 55]';             % [DOC]    cm, distance to outer wall from odometry
P.sf.us  = [41 55 46 50 44 50]';             % [DOC]    cm, ultrasonic
P.sf.rateUp = 0.1; P.sf.rateDown = 0.5; P.sf.rateRecover = 0; P.sf.thr = 4; % [CODE]
P.sf.stableN = 300; P.sf.recoverN = 600;     % [CODE]
P.sf.useUsGate = 10;                         % [DOC]    old method: replace if |diff| < 10
P.sf.noiseUs = 1.0;                          % [ASSUMED] ultrasonic noise sigma, cm
P.sf.outlierP = 0.05; P.sf.outlierMag = 15;  % [ASSUMED] pillar-in-beam outliers
% --- power (documentation tables) ----------------------------------------------------
P.pwr.V = [7.6 8.2];                         % [DOC]    V
P.pwr.I.idle = [0.30 0.43]; P.pwr.I.normal = [0.93 1.55]; P.pwr.I.typical = 0.855; % [DOC]    A
P.pwr.lapTime = 26; P.pwr.laps = 3;          % [DOC]    26 s per lap, 3 laps
end

% =====================================================================
%  CAMERA MODEL (pinhole, THEORETICAL)
% =====================================================================
function [lat, fwd] = pix2ground(u, v, P, over)
% Ground position (cm) of the pillar-centre ray for Pixy pixel (u, v).
% lat: to the right of the camera axis, fwd: ahead along heading.
pp = P.pixy;
if nargin > 3, pp = merge_struct(pp, over); end
fx = (pp.W/2) / tand(pp.fov(1)/2);  fy = (pp.H/2) / tand(pp.fov(2)/2);
rc1 = (u - (pp.W-1)/2) / fx;  rc2 = (v - (pp.H-1)/2) / fy;
a = pp.alpha;
% camera axes in world (x right, y forward, z up)
opt = [0 cosd(a) -sind(a)];  dn = [0 -sind(a) -cosd(a)];
dx = rc1*1;                       % right vector is [1 0 0]
dy = rc2.*dn(2) + opt(2);
dz = rc2.*dn(3) + opt(3);
t = (pp.zc - pp.h) ./ dz;
lat = t .* dx;  fwd = t .* dy;
end

function s = merge_struct(s, o)
f = fieldnames(o);
for i = 1:numel(f), s.(f{i}) = o.(f{i}); end
end

function x = xt_linear_readme(y, P)
p = polyfit(P.readme.pts(:,1), P.readme.pts(:,2), 1);   % y = m x + q
x = (y - p(2)) ./ p(1);
end

function x = xt_quadratic(y, P)
c = P.quad.coef;                                        % y = a x^2 + b x + c0
D = c(2)^2 - 4*c(1)*(c(3) - y);
x = (-c(2) - sqrt(max(D, 0))) ./ (2*c(1));              % right-hand branch
end

function x = xt_program(y, P)
x = P.prog.red(1)*y + P.prog.red(2);
end

% =====================================================================
%  PROJECT 1: OBSTACLE AVOIDANCE
% =====================================================================
function F = oa_figures(P, ~)
F = {};
pts = P.readme.pts;
p = polyfit(pts(:,1), pts(:,2), 1);
assert(abs(p(1) + 2.375) < 1e-9 && abs(p(2) - 245.375) < 1e-9, 'documentation linear model not reproduced');

xx = linspace(-20, 110, 300);
% ---- OA-01
f = newfig();
plot(xx, polyval(p, xx), '-', 'Color', [0.80 0.20 0.20]); hold on
plot(pts(:,1), pts(:,2), 'ko', 'MarkerFaceColor', 'k', 'MarkerSize', 8);
text(pts(1,1)+3, pts(1,2)+6, '(33, 167)'); text(pts(2,1)+3, pts(2,2)+6, '(73, 72)');
xlim([-20 110]); ylim([0 200]); grid on
xlabel('Pixy x (pixel, 0..255)'); ylabel('Pixy y (pixel, 0..199)');
title(sprintf('OA-01 Linear model y = %.3f x + %.3f', p(1), p(2)));
legend({'y = -2.375x + 245.375', 'documentation points'}, 'Location', 'northeast');
F(end+1,:) = keep('OA-01_Linear_Model', f);

% ---- OA-02
f = newfig();
c = P.quad.coef;
plot(xx, polyval(c, xx), '-', 'Color', [0.80 0.20 0.20]); hold on
plot(P.quad.pts(:,1), P.quad.pts(:,2), 'ks', 'MarkerFaceColor', [0.3 0.5 0.8], 'MarkerSize', 8);
xv = -c(2)/(2*c(1));
plot(xv, polyval(c, xv), 'k^', 'MarkerFaceColor', 'y');
xlim([-20 110]); ylim([0 200]); grid on
xlabel('Pixy x (pixel)'); ylabel('Pixy y (pixel)');
title(sprintf('OA-02 Quadratic model y = %.4f x^2 %+.4f x %+.2f  [DIGITIZED]', c(1), c(2), c(3)));
legend({'digitized parabola', 'three points from the documentation plot', sprintf('vertex x = %.1f', xv)}, 'Location', 'northeast');
F(end+1,:) = keep('OA-02_Quadratic_Model', f);

fprintf('  OA-03 data\n');
% ---- OA-03 image-space comparison + pillar-relative paths
yy = (60:0.5:199)';
xl = xt_linear_readme(yy, P); xq = xt_quadratic(yy, P); xp = xt_program(yy, P);
[latL, fwdL] = pix2ground(xl, yy, P); [latQ, fwdQ] = pix2ground(xq, yy, P);
[latP, fwdP] = pix2ground(xp, yy, P);
fprintf('  OA-03 plot\n');
f = newfig('wide');
subplot(1,2,1)
plot(xl, yy, '-', 'Color', [0.1 0.4 0.8]); hold on
plot(xq, yy, '-', 'Color', [0.8 0.2 0.2]); plot(xp, yy, '--', 'Color', [0.2 0.6 0.2]);
plot(pts(:,1), pts(:,2), 'ko', 'MarkerFaceColor', 'k');
set(gca, 'YDir', 'reverse'); grid on; xlim([0 120]);
xlabel('target x (pixel)'); ylabel('Pixy y (pixel)  [down = closer]');
title('Target x for a given y');
legend({'linear', 'quadratic', 'linear in program (red pillar)'}, 'Location', 'southwest');
subplot(1,2,2)
plot(-latL, -fwdL, '-', 'Color', [0.1 0.4 0.8]); hold on
plot(-latQ, -fwdQ, '-', 'Color', [0.8 0.2 0.2]); plot(-latP, -fwdP, '--', 'Color', [0.2 0.6 0.2]);
plot(0, 0, 'ks', 'MarkerFaceColor', [0.85 0.2 0.2], 'MarkerSize', 10);
rr = P.geom.W/2 + P.geom.pillar/2;
plot([rr rr], [-50 0], 'k:');
axis equal; grid on; xlim([0 30]); ylim([-50 5]);
xlabel('robot lateral offset from pillar centre (cm)'); ylabel('along-track distance to pillar (cm)');
title('Path implied by each function');
text(rr+0.5, -48, 'robot edge touches pillar');
sgtitle_compat('OA-03 Linear vs quadratic, same camera model  [THEORETICAL: pinhole, h=22 cm, tilt 40 deg, pillar centre 5 cm]');
F(end+1,:) = keep('OA-03_Linear_vs_Quadratic', f);

% ---- OA-04 clearance
clr = @(lat) abs(lat) - (P.geom.W/2 + P.geom.pillar/2);
f = newfig();
plot(fwdL, clr(latL), '-', 'Color', [0.1 0.4 0.8]); hold on
plot(fwdQ, clr(latQ), '-', 'Color', [0.8 0.2 0.2]); plot(fwdP, clr(latP), '--', 'Color', [0.2 0.6 0.2]);
plot([0 50], [0 0], 'k:');
xlim([5 35]); grid on; set(gca, 'XDir', 'reverse');
xlabel('along-track distance to pillar (cm)  [robot approaches ->]'); ylabel('clearance, gap between robot edge and pillar edge (cm)');
title('OA-04 Obstacle clearance along the approach  [THEORETICAL]');
legend({'linear', 'quadratic', 'linear in program'}, 'Location', 'northeast');
F(end+1,:) = keep('OA-04_Clearance', f);

% ---- OA-05 curvature, OA-06 steering demand
[kL, sL] = curvature(-latL, -fwdL); [kQ, sQ] = curvature(-latQ, -fwdQ); [kP, sP] = curvature(-latP, -fwdP);
f = newfig();
plot(fwdL, kL, '-', 'Color', [0.1 0.4 0.8]); hold on
plot(fwdQ, kQ, '-', 'Color', [0.8 0.2 0.2]); plot(fwdP, kP, '--', 'Color', [0.2 0.6 0.2]);
set(gca, 'XDir', 'reverse'); grid on; xlim([5 35]);
xlabel('along-track distance to pillar (cm)'); ylabel('path curvature (1/cm)');
title('OA-05 Curvature of the path implied by each function  [THEORETICAL]');
legend({'linear', 'quadratic', 'linear in program'}, 'Location', 'northwest');
F(end+1,:) = keep('OA-05_Curvature', f);

d = @(k) atand(P.geom.L .* k);
f = newfig();
plot(fwdL, d(kL), '-', 'Color', [0.1 0.4 0.8]); hold on
plot(fwdQ, d(kQ), '-', 'Color', [0.8 0.2 0.2]); plot(fwdP, d(kP), '--', 'Color', [0.2 0.6 0.2]);
plot([5 50], [P.pid.maxAngle P.pid.maxAngle], 'k:');
set(gca, 'XDir', 'reverse'); grid on; xlim([5 35]);
xlabel('along-track distance to pillar (cm)'); ylabel('kinematic steering angle  atan(L*kappa)  (deg)');
title('OA-06 Steering demand of the implied path  [THEORETICAL: bicycle model, L = 9.57 cm]');
legend({'linear', 'quadratic', 'linear in program', 'steering limit 70 deg'}, 'Location', 'northwest');
F(end+1,:) = keep('OA-06_Steering_Demand', f);

% ---- OA-07 path length (same along-track window 10..40 cm)
win = @(fw) fw >= 10 & fw <= 40;
len = @(lat, fw) arclen(-lat(win(fw)), -fw(win(fw)));
Ls = [len(latL, fwdL) len(latQ, fwdQ) len(latP, fwdP)];
f = newfig();
b = bar(Ls); set(gca, 'XTickLabel', {'linear', 'quadratic', 'linear in program'});
for k = 1:3, text(k, Ls(k)+0.3, sprintf('%.2f cm', Ls(k)), 'HorizontalAlignment', 'center'); end
ylabel('path length, along-track 40 -> 10 cm (cm)'); ylim([0 max(Ls)*1.2]); grid on
title('OA-07 Path length of the implied paths  [THEORETICAL]');
F(end+1,:) = keep('OA-07_Path_Length', f);

% ---- OA-08 success rate with Wilson 95 % interval
f = newfig();
n = [6 15]; fail = [1 1]; pS = 1 - fail./n;
[lo, hi] = wilson(n - fail, n);
bar(pS*100); hold on
errorbar(1:2, pS*100, (pS-lo)*100, (hi-pS)*100, 'k.', 'LineWidth', 1.4);
set(gca, 'XTickLabel', {sprintf('linear (1 fail / %d)', n(1)), sprintf('quadratic (1 fail / %d)', n(2))});
ylabel('success rate (%)'); ylim([0 105]); grid on
for k = 1:2, text(k, 4, sprintf('%.0f %%', pS(k)*100), 'HorizontalAlignment', 'center', 'Color', 'w', 'FontWeight', 'bold'); end
title('OA-08 Success rate with 95 % Wilson interval');
F(end+1,:) = keep('OA-08_Success_Rate', f);

% ---- OA-10 sensitivity of the lateral position at y = 120 (tornado)
y0 = 120;
base = lat_at(xt_quadratic(y0, P), y0, P, struct());
tests = { 'target x shift +-5 px', @(s) lat_at(xt_quadratic(y0, P)+s*5, y0, P, struct()), 'u';
          'Pixy y offset +-5 px', @(s) lat_at(xt_quadratic(y0+s*5, P), y0, P, struct()), 'u';
          'camera tilt +-3 deg',  @(s) lat_at(xt_quadratic(y0, P), y0, P, struct('alpha', P.pixy.alpha+3*s)), 'u';
          'camera height +-2 cm', @(s) lat_at(xt_quadratic(y0, P), y0, P, struct('h', P.pixy.h+2*s)), 'u';
          'horizontal FOV +-5 deg', @(s) lat_at(xt_quadratic(y0, P), y0, P, struct('fov', [P.pixy.fov(1)+5*s P.pixy.fov(2)])), 'u';
          'pillar centre height +-2 cm', @(s) lat_at(xt_quadratic(y0, P), y0, P, struct('zc', P.pixy.zc+2*s)), 'u' };
dv = zeros(size(tests,1), 2);
for k = 1:size(tests,1)
    dv(k,:) = [tests{k,2}(-1) tests{k,2}(+1)] - base;
end
[~, ord] = sort(max(abs(dv), [], 2));
f = newfig();
barh(dv(ord,:), 'stacked'); grid on; legend({'parameter decreased', 'parameter increased'}, 'Location', 'southeast')
set(gca, 'YTickLabel', tests(ord,1));
xlabel(sprintf('change of lateral distance to pillar (cm), baseline %.1f cm', abs(base)));
title('OA-10 Parameter sensitivity of the quadratic path at y = 120  [THEORETICAL]');
F(end+1,:) = keep('OA-10_Sensitivity', f);
end

function l = lat_at(u, v, P, over)
l = pix2ground(u, v, P, over);
end

function [k, s] = curvature(x, y)
x = x(:); y = y(:);
n = numel(x);
sm = @(a) conv(a, ones(9,1)/9, 'same');
xs = sm(x); ys = sm(y);
xs(1:4) = x(1:4); xs(n-3:n) = x(n-3:n); ys(1:4) = y(1:4); ys(n-3:n) = y(n-3:n);
dx = gradient(xs); dy = gradient(ys); ddx = gradient(dx); ddy = gradient(dy);
k = abs(dx.*ddy - dy.*ddx) ./ max((dx.^2 + dy.^2).^1.5, eps);
s = cumsum([0; hypot(diff(xs), diff(ys))]);
k([1:5, n-4:n]) = NaN;
end

function L = arclen(x, y)
L = sum(hypot(diff(x(:)), diff(y(:))));
end

function [lo, hi] = wilson(k, n)
z = 1.96; ph = k./n;
den = 1 + z^2./n;
ctr = (ph + z^2./(2*n)) ./ den;
hw = z*sqrt(ph.*(1-ph)./n + z^2./(4*n.^2)) ./ den;
lo = ctr - hw; hi = ctr + hw;
end

% =====================================================================
%  PROJECT 2: SENSOR FUSION / ODOMETRY
% =====================================================================
function [F, M] = sf_figures(P, M)
F = {};
t = P.sf.t; odo = P.sf.odo; us = P.sf.us; dd = odo - us;
% ---- SF-01 (documentation graph reproduced)
f = newfig();
plot(t, odo, 'o-', 'Color', [0.2 0.65 0.2], 'MarkerFaceColor', [0.2 0.65 0.2]); hold on
plot(t, us, 'd-', 'Color', [0.85 0.35 0.1], 'MarkerFaceColor', [0.85 0.35 0.1]);
for k = 1:numel(t)
    text(t(k), odo(k)+0.9, num2str(odo(k)), 'HorizontalAlignment', 'center');
    text(t(k), us(k)-1.1, num2str(us(k)), 'HorizontalAlignment', 'center');
end
xlim([5 65]); ylim([38 62]); grid on
xlabel('time (s)'); ylabel('distance from robot to outer wall (cm)');
title('SF-01 Odometry vs ultrasonic  (one run, 6 samples)');
legend({'odometry', 'ultrasonic'}, 'Location', 'northwest');
F(end+1,:) = keep('SF-01_Odometry_vs_Ultrasonic', f);

% ---- SF-02 discrepancy
pf = polyfit(t, dd, 1);
f = newfig();
bar(t, dd, 0.5, 'FaceColor', [0.55 0.65 0.85]); hold on
plot(t, polyval(pf, t), 'r-');
grid on; xlabel('time (s)'); ylabel('odometry - ultrasonic (cm)');
title(sprintf('SF-02 Odometry-ultrasonic discrepancy grows %.3f cm/s', pf(1)));
legend({'difference', sprintf('linear fit, slope %.3f cm/s', pf(1))}, 'Location', 'northwest');
text(12, max(dd)*0.9, 'ultrasonic is the reference only by assumption: no ruler data');
F(end+1,:) = keep('SF-02_Discrepancy', f);
M.sf_diff_slope_cm_per_s = pf(1); M.sf_diff_mean_cm = mean(dd);
M.sf_diff_rms_cm = sqrt(mean(dd.^2));

% ---- SF-05 trust coefficient (exact program rule, synthetic delta)
dt = P.pid.dt; T = 40; n = round(T/dt); tt = (0:n-1)'*dt;
delta = 1.5 + 1.0*abs(sin(0.7*tt));            % [SIMULATED] small agreement
delta(tt >= 12 & tt < 16) = 14;                % ultrasonic sees something else
delta(tt >= 27 & tt < 28) = 9;                 % short disturbance
trust = run_trust(delta, P);
f = newfig('wide');
subplot(2,1,1); plot(tt, delta, 'Color', [0.3 0.3 0.3]); hold on
plot([0 T], [P.sf.thr P.sf.thr], 'r--'); grid on; ylabel('|X_{odo} - X_{ultra}| (cm)');
legend({'delta', 'deltathreshold = 4'}, 'Location', 'northeast');
title('SF-05 Trust coefficient, update rule of ultrasonic() in the program');
subplot(2,1,2); plot(tt, trust, 'b'); grid on; ylim([-0.05 1.05]);
xlabel('time (s)'); ylabel('trust');
text(1, 0.15, 'delta <= 4: trust += 0.1(1 - trust);   delta > 4: trust halves each cycle;   rate\_recover = 0');
F(end+1,:) = keep('SF-05_Trust_Coefficient', f);

% ---- SF-06..08 Monte-Carlo comparison with a known truth
nrun = 200; T = 60; n = round(T/dt); tt = (0:n-1)'*dt;
names = {'odometry only', 'ultrasonic only', 'program rule', 'Kalman 1-D'};
err = zeros(nrun, 4);
ex = struct();
for r = 1:nrun
    [e, ex1] = fuse_run(P, T, dt, P.sf.noiseUs, P.sf.outlierP);
    err(r,:) = e;
    if r == 1, ex = ex1; end
end
rm = sqrt(mean(err.^2, 1));
M.sf_mc_rmse = rm;
f = newfig('wide');
plot(ex.t, ex.truth, 'k-', 'LineWidth', 2); hold on
plot(ex.t, ex.odo, '-', 'Color', [0.2 0.65 0.2]); plot(ex.t, ex.us, '.', 'Color', [0.85 0.5 0.3], 'MarkerSize', 3);
plot(ex.t, ex.prog, 'b-'); plot(ex.t, ex.kf, 'm-');
grid on; xlabel('time (s)'); ylabel('lateral distance to wall (cm)');
title('SF-06 Fusion output, one Monte-Carlo run');
legend({'truth (known only in simulation)', 'odometry', 'ultrasonic', 'program rule', 'Kalman 1-D'}, 'Location', 'eastoutside');
F(end+1,:) = keep('SF-06_Fusion_Output', f);

f = newfig();
bar(rm); set(gca, 'XTickLabel', names); grid on
for k = 1:4, text(k, rm(k)+0.05, sprintf('%.2f', rm(k)), 'HorizontalAlignment', 'center'); end
ylabel('RMSE of position estimate (cm)');
title(sprintf('SF-07 Estimation error, %d runs of 60 s', nrun));
F(end+1,:) = keep('SF-07_Fusion_Improvement', f);

% noise sweep
sig = [0.25 0.5 1 2 3 4];
R = zeros(numel(sig), 4);
for i = 1:numel(sig)
    ee = zeros(60, 4);
    for r = 1:60, ee(r,:) = fuse_run(P, T, dt, sig(i), P.sf.outlierP); end
    R(i,:) = sqrt(mean(ee.^2, 1));
end
f = newfig();
plot(sig, R(:,1), 'o-', 'Color', [0.2 0.65 0.2]); hold on
plot(sig, R(:,2), 's-', 'Color', [0.85 0.5 0.3]); plot(sig, R(:,3), '^-', 'Color', 'b'); plot(sig, R(:,4), 'd-', 'Color', 'm');
grid on; xlabel('ultrasonic noise sigma (cm)'); ylabel('RMSE (cm)');
title('SF-08 Noise sensitivity of each estimator');
legend(names, 'Location', 'northwest');
F(end+1,:) = keep('SF-08_Noise_Sensitivity', f);
M.sf_noise_sigma = sig; M.sf_noise_rmse = R;
end

function trust = run_trust(delta, P)
% Exact transcription of the trust update in ultrasonic() of main.py.
s = P.sf; trust = zeros(size(delta)); tr = 0; stable = 0; recov = 0; last = 0;
for i = 1:numel(delta)
    d = delta(i);
    if s.thr >= d
        tr = tr + (1 - tr)*s.rateUp; stable = 0; recov = 0;
    else
        if abs(last - d) < 4, stable = stable + 1; else, stable = 0; end
        if stable > s.stableN
            tr = tr + s.rateRecover*(1 - tr);
        else
            recov = recov + 1;
            if recov > s.recoverN, tr = tr + s.rateRecover*(1 - tr);
            else, tr = tr - s.rateDown*tr; end
        end
    end
    last = d; trust(i) = tr;
end
end

function [e, ex] = fuse_run(P, T, dt, sigUs, pOut)
% Lateral distance estimation with a known truth (simulation only).
n = round(T/dt); t = (0:n-1)'*dt; s = P.sf;
truth = 50 + 5*sin(2*pi*t/20);                 % robot weaves slightly around lane centre line
dX = [0; diff(truth)];
bias = 0.08 + 0.03*randn;                      % [ASSUMED] odometry drift rate, cm/s (order of SF-02 slope)
odoStep = dX + bias*dt + 0.02*randn(n,1);      % odometry increment with drift + random walk
us = truth + sigUs*randn(n,1);
% outliers come in bursts of 0.5 s (a pillar enters the beam)
burst = false(n,1); i = 1;
while i < n
    L = round(0.5/dt);
    if rand < pOut/L, burst(i:min(n,i+L)) = true; i = i + L; end   % duty cycle ~ pOut
    i = i + 1;
end
us(burst) = us(burst) + P.sf.outlierMag*(1 + 0.3*rand);
% estimators
odoOnly = 50 + cumsum(odoStep) - dX(1);
xp = truth(1); xk = truth(1); Pk = 1; tr = 0; stable = 0; recov = 0; last = 0;
prog = zeros(n,1); kf = zeros(n,1);
Q = (0.02)^2 + 1e-4; Rk = max(sigUs, 0.1)^2;
xkf = truth(1);
for i = 1:n
    % --- program rule: odometry integrates from the fused value
    xo = xp + odoStep(i);
    d = abs(xo - us(i));
    gate = ~burst(i);                          % [ASSUMED] pixy_ok/use_ultra gate is false while a pillar is in the beam
    if s.thr >= d, tr = tr + (1 - tr)*s.rateUp; stable = 0; recov = 0;
    else
        if abs(last - d) < 4, stable = stable + 1; else, stable = 0; end
        if stable > s.stableN || recov > s.recoverN, tr = tr + s.rateRecover*(1 - tr);
        else, recov = recov + 1; tr = tr - s.rateDown*tr; end
    end
    last = d;
    if gate, xp = us(i); else, xp = tr*us(i) + (1 - tr)*xo; end
    prog(i) = xp;
    % --- 1-D Kalman filter (alternative, proposed)
    xpred = xkf + odoStep(i); Pk = Pk + Q;
    innov = us(i) - xpred; S = Pk + Rk;
    if innov^2 / S < 9, K = Pk/S; xkf = xpred + K*innov; Pk = (1 - K)*Pk;   % 3-sigma gate
    else, xkf = xpred; end
    kf(i) = xkf;
end
e = [sqrt(mean((odoOnly - truth).^2)), sqrt(mean((us - truth).^2)), ...
     sqrt(mean((prog - truth).^2)), sqrt(mean((kf - truth).^2))];
ex = struct('t', t, 'truth', truth, 'odo', odoOnly, 'us', us, 'prog', prog, 'kf', kf);
end

% =====================================================================
%  PROJECT 3: PID STEERING
% =====================================================================
function [F, M] = pid_figures(P, M)
F = {};
base = P.pid; aim = 40; T = 1.0;
[t, th, u, e0] = steer_sim(base, aim, T);
mt = step_metrics(t, th, aim);
M.pid_baseline = mt;

% ---- PID-01
f = newfig('wide');
subplot(2,1,1); plot(t, aim*ones(size(t)), 'k--'); hold on; plot(t, th, 'b');
grid on; ylabel('steering motor angle (deg)');
legend({'reference aim = 40 deg', 'response'}, 'Location', 'southeast');
title(sprintf('PID-01 Closed loop, Kp=%.1f Ki=%.2f Kd=%.0f  (tau=%.0f ms, dt=%.0f ms)', base.Kp, base.Ki, base.Kd, base.tau*1e3, base.dt*1e3));
subplot(2,1,2); plot(t, aim - th, 'r'); grid on; xlabel('time (s)'); ylabel('error (deg)');
text(0.4, 20, sprintf('overshoot %.1f %%, settling(2%%) %.0f ms, final error %.2f deg', mt.os, mt.ts*1e3, mt.ess));
F(end+1,:) = keep('PID-01_Closed_Loop_Response', f);

% ---- PID-02/03/04
F = [F; sweep_fig(base, 'Kp', [1.4 2.0 2.7 3.5 4.5], aim, T, 'PID-02_Kp_Comparison', 'PID-02 Proportional gain')];
F = [F; sweep_fig(base, 'Ki', [0 0.03 0.1 0.3 0.6], aim, T, 'PID-03_Ki_Comparison', 'PID-03 Integral gain')];
F = [F; sweep_fig(base, 'Kd', [0 1 2 4 8], aim, T, 'PID-04_Kd_Comparison', 'PID-04 Derivative gain')];

% ---- PID-06 overshoot & settling for the sweeps
cfg = {'Kp', [1.4 2.0 2.7 3.5 4.5]; 'Kd', [0 1 2 4 8]; 'Ki', [0 0.03 0.1 0.3 0.6]};
f = newfig('wide');
for r = 1:3
    vals = cfg{r,2}; os = zeros(size(vals)); ts = os;
    for k = 1:numel(vals)
        pp = base; pp.(cfg{r,1}) = vals(k);
        [tq, thq] = steer_sim(pp, aim, T); m2 = step_metrics(tq, thq, aim);
        os(k) = m2.os; ts(k) = m2.ts*1e3;
    end
    subplot(2,3,r); bar(os); set(gca, 'XTickLabel', arrayfun(@(x) sprintf('%g', x), vals, 'UniformOutput', false)); grid on
    xlabel(cfg{r,1}); ylabel('overshoot (%)');
    subplot(2,3,3+r); bar(ts); set(gca, 'XTickLabel', arrayfun(@(x) sprintf('%g', x), vals, 'UniformOutput', false)); grid on
    xlabel(cfg{r,1}); ylabel('settling time 2 % (ms)');
end
sgtitle_compat('PID-06 Overshoot and settling time');
F(end+1,:) = keep('PID-06_Overshoot_Settling', f);

% ---- PID-08 loop-time sensitivity (gains are NOT dt-normalised in main.py)
dts = [0.005 0.010 0.020 0.040 0.080];
f = newfig();
leg = cell(size(dts));
for k = 1:numel(dts)
    pp = base; pp.dt = dts(k); [tq, thq] = steer_sim(pp, aim, T);
    plot(tq, thq); hold on; leg{k} = sprintf('dt = %g ms', dts(k)*1e3);
end
plot([0 T], [aim aim], 'k--'); grid on; ylim([-10 90]);
xlabel('time (s)'); ylabel('steering motor angle (deg)');
title('PID-08 Same gains, different loop time  (Kd and Ki act per cycle)');
legend([leg {'reference'}], 'Location', 'southeast');
F(end+1,:) = keep('PID-08_Loop_Time_Sensitivity', f);

% ---- PID-10 Kp x Kd map
Kps = 0.5:0.5:6; Kds = 0:1:10;
OS = zeros(numel(Kds), numel(Kps)); TS = OS;
for i = 1:numel(Kds)
    for j = 1:numel(Kps)
        pp = base; pp.Kp = Kps(j); pp.Kd = Kds(i);
        [tq, thq] = steer_sim(pp, aim, T); m2 = step_metrics(tq, thq, aim);
        OS(i,j) = m2.os; TS(i,j) = min(m2.ts, T)*1e3;
    end
end
f = newfig('wide');
subplot(1,2,1); imagesc(Kps, Kds, OS); set(gca, 'YDir', 'normal'); colorbar; hold on
plot(base.Kp, base.Kd, 'wp', 'MarkerFaceColor', 'w', 'MarkerSize', 12);
xlabel('Kp'); ylabel('Kd'); title('overshoot (%)');
subplot(1,2,2); imagesc(Kps, Kds, TS); set(gca, 'YDir', 'normal'); colorbar; hold on
plot(base.Kp, base.Kd, 'wp', 'MarkerFaceColor', 'w', 'MarkerSize', 12);
xlabel('Kp'); ylabel('Kd'); title('settling time 2 % (ms), capped at 1000');
sgtitle_compat('PID-10 Kp-Kd performance map, star = current setting');
F(end+1,:) = keep('PID-10_Parameter_Map', f);
end

function [t, th, u, err] = steer_sim(pid, aim, T)
% Transcription of PID_Steering() in main.py with a first-order speed actuator.
dt = pid.dt; n = round(T/dt); t = (0:n)'*dt;
th = zeros(n+1,1); w = 0; prevE = 0; S = 0; u = zeros(n+1,1); err = zeros(n+1,1);
for i = 1:n
    e = aim - th(i); err(i) = e;
    pd = pid.Kp*e + pid.Kd*(e - prevE); prevE = e;
    old = S; S = old/pid.leak + e;
    cmd = pid.Ki*old + pd;
    cmd = max(-100, min(100, cmd)); u(i) = cmd;       % motor.run(percent_to_dps)
    target = cmd*pid.dpsPerPct;
    w = w + (target - w)*(1 - exp(-dt/pid.tau));       % speed controller lag
    th(i+1) = th(i) + w*dt;
end
err(n+1) = aim - th(n+1); u(n+1) = u(n);
end

function m = step_metrics(t, y, ref)
os = max(0, (max(y) - ref)/ref*100);
band = 0.02*ref; out = find(abs(y - ref) > band);
if isempty(out), ts = 0; elseif out(end) >= numel(t), ts = t(end); else, ts = t(out(end)+1); end
m = struct('os', os, 'ts', ts, 'ess', abs(ref - y(end)));
end

function F = sweep_fig(base, field, vals, aim, T, fname, ttl)
f = newfig(); leg = cell(size(vals));
for k = 1:numel(vals)
    pp = base; pp.(field) = vals(k); [t, th] = steer_sim(pp, aim, T);
    plot(t, th); hold on; leg{k} = sprintf('%s = %g', field, vals(k));
end
plot([0 T], [aim aim], 'k--'); grid on; ylim([-5 90]);
xlabel('time (s)'); ylabel('steering motor angle (deg)');
title([ttl '  (other gains as in the program)']);
legend([leg {'reference'}], 'Location', 'southeast');
F = keep(fname, f);
end

% =====================================================================
%  VEHICLE GEOMETRY, ODOMETRY CHECK AND POWER
% =====================================================================
function [F, M] = vd_pwr_figures(P, M)
F = {};
% ---- VD-01 turning radius (bicycle model; same for steering at either end)
dl = (2:1:70)';
R = P.geom.L ./ tand(dl);
f = newfig();
semilogy(dl, R); grid on; hold on
plot([P.pid.maxAngle P.pid.maxAngle], [1 1e3], 'k:');
xlabel('steering angle of the steered wheels (deg)'); ylabel('turning radius at the axle centre (cm)');
title(sprintf('VD-01 Kinematic turning radius, L = %.2f cm  [THEORETICAL]', P.geom.L));
text(40, 80, 'If 70 deg is the wheel angle, R = 3.5 cm: smaller than the robot. Needs confirmation.');
F(end+1,:) = keep('VD-01_Turning_Radius', f);
M.vd_R_at_70deg_cm = P.geom.L / tand(70);

% ---- odometry constant check (numeric, goes to the table)
cm2deg = 360*P.geom.gear^-1 ...
    / (2*pi*P.geom.wheelR);
M.odo_cm2deg_model = cm2deg;
M.odo_cm2deg_code = P.geom.cm2deg;
M.odo_check_rel_err_pct = (cm2deg - P.geom.cm2deg)/P.geom.cm2deg*100;
% speed predicted by the gear train at 20 % power
dps = P.drive.speedPct*P.pid.dpsPerPct;
M.v_model_cm_s = dps / P.geom.cm2deg;
M.v_readme_cm_s = P.drive.vReadme;

% ---- PWR-03 power by mode (documentation, THEORETICAL)
V = P.pwr.V;
modes = {'Idle', 'Normal (max est.)', 'Typical case'};
pmin = [V(1)*P.pwr.I.idle(1), V(1)*P.pwr.I.normal(1), V(1)*P.pwr.I.typical];
pmax = [V(2)*P.pwr.I.idle(2), V(2)*P.pwr.I.normal(2), V(2)*P.pwr.I.typical];
f = newfig();
for k = 1:3
    bar(k, (pmin(k)+pmax(k))/2, 0.5, 'FaceColor', [0.6 0.75 0.9]); hold on
    plot([k k], [pmin(k) pmax(k)], 'k-', 'LineWidth', 3);
    text(k+0.3, pmax(k), sprintf('%.2f - %.2f W', pmin(k), pmax(k)));
end
set(gca, 'XTick', 1:3, 'XTickLabel', modes); grid on; xlim([0.4 3.9]);
ylabel('electrical power (W)');
title('PWR-03 Power by mode  [THEORETICAL: documentation current estimates x 7.6-8.2 V]');
F(end+1,:) = keep('PWR-03_Power_By_Mode', f);
M.pwr_typical_W = [pmin(3) pmax(3)];

% ---- PWR-05 energy per run
tRun = P.pwr.lapTime*P.pwr.laps;
Emin = pmin*tRun; Emax = pmax*tRun;
f = newfig();
for k = 1:3
    bar(k, (Emin(k)+Emax(k))/2, 0.5, 'FaceColor', [0.9 0.75 0.55]); hold on
    plot([k k], [Emin(k) Emax(k)], 'k-', 'LineWidth', 3);
    text(k+0.3, Emax(k), sprintf('%.0f - %.0f J', Emin(k), Emax(k)));
end
set(gca, 'XTick', 1:3, 'XTickLabel', modes); grid on; xlim([0.4 3.9]);
ylabel(sprintf('energy for %d laps x %d s (J)', P.pwr.laps, P.pwr.lapTime));
title('PWR-05 Energy of the 3-lap part of one run  [THEORETICAL]  (parking not included)');
F(end+1,:) = keep('PWR-05_Energy_Per_Run', f);
end

% =====================================================================
%  HELPERS
% =====================================================================
function out = keep(name, fig)
% Save one figure as PNG and close it.
figDir = getappdata(0, 'ByFlameFigDir');
fprintf('  %s ... ', name);
drawnow;
save_png(fig, fullfile(figDir, [name '.png']));
close(fig);
fprintf('ok\n');
out = {name, []};
end

function f = newfig(kind)
if nargin < 1, kind = 'std'; end
if strcmp(kind, 'wide'), pos = [100 100 1200 600]; else, pos = [100 100 900 560]; end
f = figure('Visible', 'off', 'Color', 'w', 'Position', pos); try, theme(f, 'light'); catch, end
end

function sgtitle_compat(txt)
if exist('sgtitle', 'file') || exist('sgtitle', 'builtin')
    sgtitle(txt, 'FontSize', 12, 'FontWeight', 'bold');
else
    axes('Position', [0 0.95 1 0.05], 'Visible', 'off');
    text(0.5, 0.5, txt, 'HorizontalAlignment', 'center', 'FontWeight', 'bold');
end
end

function save_png(fig, file)
try
    exportgraphics(fig, file, 'Resolution', 200);
catch
    print(fig, file, '-dpng', '-r150');
end
end

function write_metrics(M, file)
fid = fopen(file, 'w'); fprintf(fid, 'name,value\n');
fn = fieldnames(M);
for i = 1:numel(fn)
    v = M.(fn{i});
    if isstruct(v)
        g = fieldnames(v);
        for j = 1:numel(g), fprintf(fid, '%s.%s,%.6g\n', fn{i}, g{j}, v.(g{j})); end
    else
        fprintf(fid, '%s,%s\n', fn{i}, mat2str(v(:)', 6));
    end
end
fclose(fid);
end
