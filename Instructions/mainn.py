# FE 2026 | team ByFlame (QZOFlame)
# Pybricks MicroPython for EV3 (beta firmware)
#
# This is our EV3-G program run2026 moved to python.
# The logic is the same as in the block program, only the structure is different:
# every loop = read sensors -> our blocks -> PID regulator + motors.
# Names of variables and My Blocks are the same as in EV3-G,
# so it is easy to compare with the old .ev3 file.

from pybricks.hubs import EV3Brick
from pybricks.ev3devices import Motor,UltrasonicSensor,GyroSensor,ColorSensor
from pybricks.iodevices import I2CDevice, LUMPDevice
from pybricks.parameters import Port, Stop
from pybricks.tools import wait, StopWatch
from umath import sin,cos,asin,atan,sqrt,fmod,pi



# ports
PIXY_PORT = Port.S1
GYRO_PORT = Port.S2
COLOR_PORT = Port.S4
US_PORT = Port.S3

# 100% of the EV3 motor block in deg/s
SPEED_DPS = 1560

# steering limits and acceleration of motors C (steering) and D (ultrasonic)
STEER_LIMIT = 75 # aim is always between -75 and 75
STEER_ACCEL = 20000
ULTRA_ACCEL = 20000  # without it motor D was too slow and did not reach the other side

# Align_Steering: wheels go right until they stop, that point is 83 from the center
STEER_ALIGN_POWER = 80
STEER_RIGHT_SIGN=1
STEER_STALL_MS = 200
STEER_CENTER_FROM_RIGHT = 83
STEER_CENTER_TOLERANCE = 2

# PID regulator of the steering motor (race / parking)
STEER_KP = 2.7
STEER_KD = 1
STEER_KI=0.03
PARK_STEER_KP = 1.4
PARK_STEER_KD = 5
PARK_STEER_KI = 0.03
# gyro PD and the center line
GYRO_KP = 1.4
GYRO_KD = 3
PARK_GYRO_KP = 2.5
PARK_GYRO_KD=10
CENTER_KP = 1.6
# speeds in %, FIRST_SPEED after the first color line, SECOND_SPEED after the second
SPEED = 20
FIRST_SPEED = 15
SECOND_SPEED = 20
TURN_VALUE = 89.9 # Gyro_Zero changes by this on every turn

# all beeps are short
SOUND_SEC = 0.1
SOUND_BLOCKING=False

# Pixy2 in LEGO I2C mode, we read it every 20 ms
PIXY_ADDR = 0x01
PIXY_PERIOD_MS = 20

# 0 = loop runs as fast as it can, terminal is updated every 200 ms
CYCLE_MS = 0
PRINT_MS = 200


# EV3 math block works in degrees, so we do the same here
def dsin(x):
    return sin(x * pi / 180)



def dcos(x):
    return cos(x * pi / 180)


def dasin(x):
    if x > 1 or x < -1:
        return float("nan")
    return asin(x) * 180 / pi


# atan2 like in the UsefulTools block
def datan2(y, x):
    if x == 0:
        if y == 0:
            return 0
        if y > 0:
            return 90
        return -90
    r = atan(y / x) * 180 / pi
    if x > 0:
        return r
    if y >= 0:
        return r + 180
    return r - 180


# clamp from UsefulTools
def clamp(value,low,high):
    if high > value and value > low:
        return value
    if value > low:
        return high
    return low


def inside(low, value, high):
    return low <= value <= high


# all variables of the EV3 program, same names
class G:
    Gyro_Angle = 0
    Gyro_Zero = 0
    KP_Gyro = 0
    KD_Gyro = 0
    Previous_Error_Gyro = 0
    KP_Center = 0
    TurnValue = 0
    Turn_aim = 0
    TurnsCount = 0
    Clock_Wise=False
    steering_on = False
    aim=0
    Previous_Error_Steering=0
    SUM_Error = 0
    Speed = 0
    firstspeed=0
    secspeed = 0
    X = 0
    Y = 0
    Previous_X = 0
    Previous_Y = 0
    X1prepare = 0
    Y1prepare = 0
    X2prepare = 0
    Y2prepare = 0
    isBlue = False
    isRed = False
    prepare = False
    ColorBool = False
    Started = False
    firstturn = False
    Pixy_X = 0
    Pixy_Y = 0
    Signature = 0
    PixyBool = False
    limit = 0
    initialLimit = 0
    FinPix=False
    UltraSound_value = 0
    error_ultra = 0
    positionultra = 0
    truepositionultra = 0
    movedone = False
    X_ultra = 0
    delta = 0
    deltathreshold = 0
    Last_delta = 0
    trust = 0
    rate_up = 0
    ratedown = 0
    rate_recover = 0
    stable_counter = 0
    recover_counter = 0
    allowkalman = False
    parking=False
    startpark = False
    ParkingSearch = False
    MainBool = False
    firsttime = False


# ---------- hardware ----------
ev3 = EV3Brick()
clock = StopWatch()

not_found = []


def err_no(error):
    if len(error.args) > 0:
        return "Errno " + str(error.args[0])
    return "?"


# if something is not plugged in we collect it here and show everything at once
def new_motor(port, name):
    try:
        return Motor(port)
    except Exception as error:
        not_found.append("Motor " + name + "  (" + err_no(error) + ")")
        return None


mot={
    "A": new_motor(Port.A, "A (zhuris)"),
    "B": new_motor(Port.B, "B (zhuris)"),
    "C": new_motor(Port.C, "C (rul)"),
    "D": new_motor(Port.D, "D (ultra buru)"),
}

try:
    # faster reaction of the steering motor
    speed_limit, accel_limit, torque_limit = mot["C"].control.limits()
    mot["C"].control.limits(speed_limit, STEER_ACCEL, torque_limit)
except Exception:
    pass

try:
    # Pybricks speeds the motor up slowly, EV3 block gives full power at once
    speed_limit, accel_limit, torque_limit = mot["D"].control.limits()
    mot["D"].control.limits(speed_limit, ULTRA_ACCEL, torque_limit)
except Exception:
    pass

try:
    ultrasonic_sensor = UltrasonicSensor(US_PORT)
except Exception as error:
    ultrasonic_sensor = None
    not_found.append("Ultrasonic, port " + str(US_PORT) + "  (" + err_no(error) + ")")


# gyro and color sensor are read in raw (LUMP) mode, like in EV3
# reset block = change the gyro mode and back, then the angle is 0
class GyroRaw:

    def __init__(self,port):
        self.lump = None
        self.sensor = None
        try:
            self.lump = LUMPDevice(port)
            self.lump.read(0)
        except Exception:
            self.lump=None
            self.sensor=GyroSensor(port)

    def angle(self):
        if self.lump is not None:
            values = self.lump.read(0)
            return values[0]
        return self.sensor.angle()

    def reset(self):
        if self.lump is not None:
            self.lump.read(1)
            self.lump.read(0)
        else:
            self.sensor.reset_angle(0)


# mode 4 = raw RGB
class ColorRaw:

    def __init__(self, port):
        self.lump=None
        self.sensor = None
        try:
            self.lump = LUMPDevice(port)
            self.lump.read(4)
        except Exception:
            self.lump = None
            self.sensor = ColorSensor(port)

    def read(self):
        if self.lump is not None:
            values = self.lump.read(4)
            return values[0], values[1], values[2]
        r, g, b = self.sensor.rgb()
        return r * 10.2, g * 10.2, b * 10.2


# Pixy block gives the signature as octal digits, here we turn it back
def oct_to_dec(n):
    result = 0
    place = 1
    for i in range(4):
        result = result + (n % 8) * place
        n = n // 8
        place = place * 10
    result = result + n * place
    return result


# Pixy2 camera. request 0x50 returns 6 bytes:
# signature (2 bytes), x 0-255, y 0-199, width, height
# if the cable is pulled out we try to connect again every 0.5 s
class PixyCam:

    def __init__(self, port):
        self.port = port
        self.device = None
        self.signature = 0
        self.x = 0
        self.y = 0
        self.width=0
        self.height = 0
        self.last_read = -100000
        self.last_connect = -100000
        self.connect()

    def connect(self):
        try:
            self.device = I2CDevice(self.port, PIXY_ADDR, custom=True)  # without custom=True Pixy was not found
        except Exception:
            self.device = None

    def update(self, now):
        if now - self.last_read < PIXY_PERIOD_MS:
            return
        self.last_read=now

        if self.device is None:
            if now - self.last_connect < 500:
                return
            self.last_connect=now
            self.connect()
            if self.device is None:
                return

        try:
            data=self.device.read(0x50, 6)
        except OSError:
            self.device=None
            self.last_connect = now
            self.signature = 0
            self.x = 0
            self.y=0
            self.width = 0
            self.height = 0
            return

        raw_signature = data[0] + 256 * data[1]
        self.signature = oct_to_dec(raw_signature)
        self.x=data[2]
        self.y = data[3]
        self.width = data[4]
        self.height = data[5]


try:
    gyro=GyroRaw(GYRO_PORT)
except Exception as error:
    not_found.append("Gyro, port " + str(GYRO_PORT) + "  (" + err_no(error) + ")")
try:
    color = ColorRaw(COLOR_PORT)
except Exception as error:
    not_found.append("Color, port " + str(COLOR_PORT) + "  (" + err_no(error) + ")")
# robot can drive without Pixy too, so it is only a warning
pixy = PixyCam(PIXY_PORT)
if pixy.device is None:
    print("ESKERTU: Pixy, port " + str(PIXY_PORT) + " tabylmady (keiin qaita qosylyp koredi)")

if len(not_found) > 0:
    print("TABYLMADY:")
    for item in not_found:
        print("  - " + item)
    print("Kabelderdi jane porttardy tekseriniz.")
    raise SystemExit

# ---------- one loop ----------
# S = everything we read from the sensors in this loop
class S:
    time = 0
    cycle_ms = 0
    cycle_max = 0
    gyro=0
    distance = 0.0
    red=0
    green = 0
    blue=0
    pixy_signature = 0
    pixy_x = 0
    pixy_y = 0
    pixy_height = 0
    encoder = {"A": 0, "B": 0, "C": 0, "D": 0}
    done = {"A": True, "B": True, "C": True, "D": True}


# start of every loop: read all sensors one time
# odometry is here too, so it keeps working after aleria is finished
def sensors():
    now=clock.time()
    S.cycle_ms = now - S.time
    if S.cycle_ms > S.cycle_max:
        S.cycle_max = S.cycle_ms
    S.time=now
    S.gyro = gyro.angle()
    S.distance = ultrasonic_sensor.distance() / 10
    S.red, S.green, S.blue = color.read()
    pixy.update(S.time)
    S.pixy_signature = pixy.signature
    S.pixy_x=pixy.x
    S.pixy_y = pixy.y
    S.pixy_height = pixy.height
    for name in "ABCD":
        S.encoder[name] = mot[name].angle()
        S.done[name] = mot[name].done()
    G.Gyro_Angle=S.gyro
    Main_Odometry()


# during the loop motor commands are only saved, they are sent in motors()
class Cmd:

    def __init__(self):
        self.mode = "coast"
        self.speed = 0
        self.amount = 0
        self.brake_at_end = False
        self.new = False


out_cmd = {
    "A": Cmd(),
    "B": Cmd(),
    "C": Cmd(),
    "D": Cmd(),
}

class Sound:
    frequency = 0
    duration = 0
    volume = 100
    new = False
    stop_time=-1


reset_gyro = False


def pct2dps(percent):
    return clamp(percent, -100, 100) * SPEED_DPS / 100

# send saved commands to the motors, nothing here waits (wait=False)
def send_out():
    global reset_gyro

    for name in "ABCD":
        cmd = out_cmd[name]
        if not cmd.new:
            continue
        cmd.new = False
        motor = mot[name]
        if cmd.brake_at_end:
            then = Stop.BRAKE
        else:
            then = Stop.COAST

        if cmd.mode == "run":
            motor.run(pct2dps(cmd.speed))
        elif cmd.mode == "dc":
            motor.dc(clamp(cmd.speed, -100, 100))
        elif cmd.mode == "brake":
            motor.brake()
        elif cmd.mode == "coast":
            motor.stop()
        elif cmd.mode == "time":
            motor.run_time(pct2dps(cmd.speed), int(cmd.amount * 1000), then=then, wait=False)
        elif cmd.mode == "angle":
            motor.run_angle(pct2dps(cmd.speed), cmd.amount, then=then, wait=False)

    if reset_gyro:
        reset_gyro = False
        gyro.reset()

    if Sound.new:
        Sound.new = False
        try:
            ev3.speaker.volume(Sound.volume)
            if SOUND_BLOCKING:
                ev3.speaker.beep(int(Sound.frequency), int(SOUND_SEC * 1000))
            else:
                ev3.speaker.beep(int(Sound.frequency), -1)  # beep does not wait, we stop it after 0.1 s
                Sound.stop_time = clock.time() + SOUND_SEC * 1000
        except Exception:
            pass
    if Sound.stop_time >= 0 and clock.time() >= Sound.stop_time:
        Sound.stop_time = -1
        try:
            ev3.speaker.beep(500, 0)
        except Exception:
            pass


# terminal: text stays in one place and does not scroll down
CLS = "\x1b[2J"
HOME = "\x1b[H"
EOL = "\x1b[K"

last_print=-100000

# round(x, 1) does not work in this firmware, so one decimal by hand
def fmt1(value):
    if value != value:
        return "nan"
    if value > 1000000 or value < -1000000:
        return str(value)
    if value >= 0:
        tenths = int(value * 10 + 0.5)
        sign = ""
    else:
        tenths = int(-value * 10 + 0.5)
        sign = "-"
    if tenths == 0:
        sign = ""
    return sign + str(tenths // 10) + "." + str(tenths % 10)


# X, Y, turns, loop time, gyro, ultrasonic and what Pixy sees
def show():
    global last_print
    if PRINT_MS <= 0:
        return
    if S.time - last_print < PRINT_MS:
        return
    last_print = S.time

    if S.pixy_signature == 0:
        pixy_text = "Pixy:   blok joq"
    else:
        pixy_text = ("Pixy:   sig " + str(S.pixy_signature)
                     + "   x " + str(S.pixy_x)
                     + "   y " + str(S.pixy_y)
                     + "   h " + str(S.pixy_height))

    lines=[
        "X: " + fmt1(G.X) + " sm    Y: " + fmt1(G.Y) + " sm",
        "Turns:  " + str(G.TurnsCount) + "    cikl: " + str(S.cycle_ms) + " ms (max " + str(S.cycle_max) + ")",
        "Gyro:   " + str(S.gyro) + "   (Gyro_Zero " + fmt1(G.Gyro_Zero) + ")",
        "Ultra:  " + fmt1(S.distance) + " sm",
        pixy_text,
    ]

    text = HOME
    for i in range(len(lines)):
        text = text + lines[i] + EOL
        if i < len(lines) - 1:
            text = text + "\n"
    print(text, end="")
    S.cycle_max = 0


# end of every loop: PID regulator of the steering, then motors, sound and terminal
# PID is here because it needs the aim that was counted in this loop
def motors():
    if G.steering_on:
        if G.parking:
            PID_Steering(PARK_STEER_KP,PARK_STEER_KD,PARK_STEER_KI)
        else:
            PID_Steering(STEER_KP, STEER_KD, STEER_KI)
    send_out()
    show()
    if CYCLE_MS > 0:
        rest = CYCLE_MS - (clock.time() - S.time)
        if rest > 0:
            wait(rest)

# ---------- EV3 blocks ----------
def MediumMotorUnlimited(name, speed):
    cmd = out_cmd[name]
    cmd.mode = "run"
    cmd.speed = speed
    cmd.new = True


# like the RawMotor block: direct power, no speed control
def raw_motor(name, power):
    cmd = out_cmd[name]
    cmd.mode = "dc"
    cmd.speed = power
    cmd.new = True


def MoveTankStop(brake):
    for name in "AB":
        cmd = out_cmd[name]
        if brake:
            cmd.mode = "brake"
        else:
            cmd.mode = "coast"
        cmd.new = True


def MediumMotorTime(name, speed, seconds, brake):
    cmd = out_cmd[name]
    cmd.mode = "time"
    cmd.speed=speed
    cmd.amount = seconds
    cmd.brake_at_end = brake
    cmd.new = True


def MediumMotorDistance(name, speed, degrees, brake):
    cmd=out_cmd[name]
    cmd.mode = "angle"
    cmd.speed=speed
    cmd.amount=degrees
    cmd.brake_at_end=brake
    cmd.new = True



def MoveTankDistance(speed_left, speed_right, degrees, brake):
    MediumMotorDistance("B", speed_left, degrees, brake)
    MediumMotorDistance("A", speed_right, degrees, brake)

def PlayTone(frequency, duration, volume):
    Sound.frequency = frequency
    Sound.duration = duration
    Sound.volume = volume
    Sound.new = True



def GyroDegrees():
    return S.gyro

def DistanceCM():
    return S.distance


def ColorSensorRGBValue():
    return S.red, S.green, S.blue


def motor_done(name):
    return S.done[name]


def secs_since(start_time):
    return (S.time - start_time) / 1000

# encoder blocks: the motor angle is never reset, we only remember where zero is
enc_zero = {"A": 0, "B": 0, "C": 0, "D": 0}
enc_last = {"A": 0, "B": 0, "C": 0, "D": 0}



def encoder_reset(name):
    enc_zero[name] = S.encoder[name]
    enc_last[name] = S.encoder[name]


def encoder_read(name):
    return S.encoder[name] - enc_zero[name]


# change since the last read, odometry uses it
def encoder_change(name):
    change=S.encoder[name] - enc_last[name]
    enc_last[name] = S.encoder[name]
    return change


t1_start = 0


# timer 1
def TimerReset1():
    global t1_start
    t1_start = S.time

def Timer1():
    return secs_since(t1_start)


# ---------- our My Blocks ----------

# gyro0: PD regulator, gyro error -> steering aim
def gyro0(error):
    G.aim = clamp(G.KP_Gyro * error + G.KD_Gyro * (error - G.Previous_Error_Gyro), -STEER_LIMIT, STEER_LIMIT)
    G.Previous_Error_Gyro = error


# keeps the robot on the center line of the straight section
def align(n0, n1, n2):
    gyro0((G.Gyro_Angle - G.Gyro_Zero) - clamp(G.KP_Center * (n0 - n1), -45, 45))

# Pixy block, linear function: red pillar -> we pass it on the right, green -> on the left.
# the closer the pillar (bigger y), the more we go to the side
def Pixy(red):
    px = G.Pixy_X
    py = G.Pixy_Y
    if red:
        target = -0.27 * py + 64
    else:
        target = 0.27 * py + 191
    G.aim=(target - px) * 0.5

# Pixy sees a pillar -> Pixy block, if not -> center line.
# after the first color line we already turn to the next side (90)
def Autopilot():
    if not G.PixyBool:
        if not G.prepare:
            x1 = G.X
            if G.Clock_Wise:
                too_far = x1 > 6
            else:
                too_far = x1 < -6
            if G.Y >= 10 and too_far:
                align(0, 0, 1)
            else:
                align(0, G.X, 1)
        else:
            if G.Clock_Wise:
                gyro0(G.Gyro_Angle - G.Gyro_Zero - 90)
            else:
                gyro0(G.Gyro_Angle - G.Gyro_Zero + 90)
    else:
        if G.Signature == 2:
            Pixy(False)
        else:
            Pixy(True)
    speed = G.Speed
    MediumMotorUnlimited("A", speed)
    MediumMotorUnlimited("B", speed)

# one turn: Gyro_Zero moves by TurnValue
def Turn():
    G.TurnsCount = G.TurnsCount + 1
    if G.Clock_Wise:
        G.Gyro_Zero = G.Gyro_Zero + G.TurnValue
    else:
        G.Gyro_Zero = G.Gyro_Zero - G.TurnValue
    PlayTone(493.883, 0.1, 100)
    G.ColorBool = False
    return G.TurnsCount == 12


# PID regulator of the steering motor C
def PID_Steering(KP, KD, KI):
    target=clamp(G.aim, -STEER_LIMIT, STEER_LIMIT)
    error = target - encoder_read("C")
    pd=KP * error + KD * (error - G.Previous_Error_Steering)
    G.Previous_Error_Steering=error
    old_sum = G.SUM_Error
    G.SUM_Error = old_sum / 1.3 + error
    MediumMotorUnlimited("C", KI * old_sum + pd)


# segmented odometry, 9.5495782 deg of the wheel = 1 cm
def Main_Odometry():
    change_a = encoder_change("A")
    change_b = encoder_change("B")
    d = (change_a + change_b) / 2
    angle=G.Gyro_Angle - G.Gyro_Zero
    G.X = (d * dsin(angle)) / 9.5495782 + G.Previous_X
    G.Y = G.Previous_Y + (d * dcos(angle)) / 9.5495782
    G.Previous_X = G.X
    G.Previous_Y = G.Y


# second color line: correct X and Y with the 30 degree diagonal line of the field
def SetOdometry():
    v1 = G.X2prepare - G.X1prepare
    v2=G.Y2prepare - G.Y1prepare
    v3=datan2(v2, v1)
    length = sqrt(v2 * v2 + v1 * v1)
    if v3 > 0:
        sign = 1
    else:
        sign = -1
    t5 = sign * (180 - abs(v3))
    if G.Clock_Wise:
        c = length * dsin(v3 + 30) / dsin(30)
        yy=-50 - c * dcos(60)
        xx=50 - c * dsin(60)
    else:
        c = length * dsin(t5 + 30) / dsin(30)
        yy = -50 - c * dcos(60)
        xx = c * dsin(60) - 50
    G.Previous_Y = yy
    G.Previous_X = xx
    G.X = 0
    G.Y = 0



# where to turn the ultrasonic (side 3 or 1), depends on the pillar Pixy sees
def ultracontroller():
    if G.Pixy_Y > 60:
        if G.Signature == 2:
            G.positionultra = 1
        else:
            G.positionultra = 3
    else:
        G.positionultra = 3


# ultrasonic block: X from the wall + Trust (our kalman-like filter)
def ultrasonic():
    d1 = DistanceCM()
    G.UltraSound_value = d1
    if d1 >= 255:
        distance = 0
    else:
        distance = d1
    if G.truepositionultra == 3:
        G.X_ultra = 43 - distance
    else:
        G.X_ultra = distance - 43

    heading=G.Gyro_Angle - G.Gyro_Zero
    # Trust goes up when ultrasonic and odometry agree and goes down when they do not
    allow = (not G.prepare) and inside(-35, heading, 35) and (G.UltraSound_value < 90)
    G.allowkalman = allow
    if allow:
        G.delta = abs(G.X - G.X_ultra)
        if G.deltathreshold >= G.delta:
            G.trust = G.trust + (1 - G.trust) * G.rate_up
            G.stable_counter = 0
            G.recover_counter = 0
        else:
            if abs(G.Last_delta - G.delta) < 4:
                G.stable_counter = G.stable_counter + 1
            else:
                G.stable_counter = 0
            if G.stable_counter > 300:
                G.trust = G.trust + G.rate_recover * (1 - G.trust)
            else:
                G.recover_counter = G.recover_counter + 1
                if G.recover_counter > 600:
                    G.trust = G.trust + G.rate_recover * (1 - G.trust)
                else:
                    G.trust = G.trust - G.ratedown * G.trust
        G.Last_delta=G.delta

    if G.Clock_Wise:
        sensor_on_wall_side = G.truepositionultra == 1
    else:
        sensor_on_wall_side = G.truepositionultra == 3
    if sensor_on_wall_side:
        if G.Clock_Wise:
            bad_signature = G.Signature == 1
        else:
            bad_signature = G.Signature == 2
        pixy_ok = not (G.Pixy_Y > 150 and bad_signature)
    else:
        y_in_middle = inside(-40, G.Y, 40)
        if G.Clock_Wise:
            bad_signature = G.Signature == 2
        else:
            bad_signature = G.Signature == 1
        pixy_ok = (not (G.Pixy_Y > 150 and bad_signature)) and y_in_middle

    every_4th_turn = fmod(G.TurnsCount, 4) == 0
    if G.Clock_Wise:
        corner_case = G.truepositionultra == 1 and 0 > G.Y
    else:
        corner_case = G.truepositionultra == 3 and 0 < G.Y

    # good reading -> X straight from the ultrasonic, otherwise mix it with Trust
    use_ultra = (G.UltraSound_value < 90
                 and G.movedone
                 and inside(-30, heading, 30)
                 and not (corner_case and every_4th_turn)
                 and pixy_ok
                 and not G.prepare)
    if use_ultra:
        G.Previous_X = G.X_ultra
    else:
        if G.movedone and G.allowkalman:
            G.trust=clamp(G.trust, 0, 1)
            G.Previous_X = G.trust * G.X_ultra + (1 - G.trust) * G.X

# rotating and ultramove work together with driving, so they can not wait inside.
# one call = one small step. *_stage = where we are now, *_done = finished
rotating_done = False
rotating_stage = 0



def rotating():
    global rotating_done, rotating_stage
    if rotating_stage == 0:
        rotating_done = False
        if G.positionultra == G.truepositionultra:
            rotating_done = True
            return
        G.movedone=False
        rotating_stage = 1
    if rotating_stage == 1:
        ultramove(G.positionultra)
        if not ultramove_done:
            return
        G.movedone = True
        rotating_stage=0
        rotating_done = True


ultramove_done = False
ultramove_stage=0
ultramove_start=0


# turns the ultrasonic with motor D: n = 1 or 3 sides, 2 middle
def ultramove(n):
    global ultramove_done, ultramove_stage, ultramove_start
    if ultramove_stage == 0:
        ultramove_done = False
        if n == 2:
            if G.truepositionultra == 3:
                MediumMotorTime("D", -10, 0.3, True)
                ultramove_stage = 1
            else:
                MediumMotorTime("D", 10, 0.3, True)
                ultramove_stage = 2
        elif n == 3:
            MediumMotorTime("D", -100, 0.4, True)
            ultramove_stage = 3
        else:
            MediumMotorTime("D", 100, 0.4, True)
            ultramove_stage = 3
        return
    if ultramove_stage == 1:
        if not motor_done("D"):
            return
        MediumMotorDistance("D", 10, 150, True)
        ultramove_stage = 3
        return
    if ultramove_stage == 2:
        if not motor_done("D"):
            return
        MediumMotorDistance("D", -10, 150, True)
        ultramove_stage = 3
        return
    if ultramove_stage == 3:
        if not motor_done("D"):
            return
        ultramove_start=S.time
        ultramove_stage = 4
        return
    if ultramove_stage == 4:
        if secs_since(ultramove_start) < 0.7:
            return
        G.truepositionultra=G.positionultra
        ultramove_stage = 0
        ultramove_done = True


# same PD as gyro0 but without the limit (Start block)
def gyro_pd_free(error):
    G.aim = G.KP_Gyro * error + G.KD_Gyro * (error - G.Previous_Error_Gyro)
    G.Previous_Error_Gyro=error


# ---------- only at the beginning ----------
Align_Steering_done = False
Configuration_done = False

# wheels go right until they stop, we call that point 83,
# then PID brings the wheels to 0
def Align_Steering():
    global Align_Steering_done
    Align_Steering_done=False

    sensors()
    G.steering_on = False
    raw_motor("C", STEER_RIGHT_SIGN * STEER_ALIGN_POWER)
    start_time = S.time
    last_angle = S.encoder["C"]
    last_move_time = S.time
    motors()
    while True:
        sensors()
        angle = S.encoder["C"]
        if abs(angle - last_angle) >= 1:
            last_angle = angle
            last_move_time=S.time
        stalled = S.time - last_move_time >= STEER_STALL_MS or secs_since(start_time) >= 3
        if stalled:
            enc_zero["C"] = S.encoder["C"] - STEER_RIGHT_SIGN * STEER_CENTER_FROM_RIGHT
            G.aim=0
            G.Previous_Error_Steering = 0
            G.SUM_Error = 0
            G.steering_on = True
            start_time = S.time
        motors()
        if stalled:
            break

    while True:
        sensors()
        finished = abs(encoder_read("C")) <= STEER_CENTER_TOLERANCE or secs_since(start_time) >= 2
        motors()
        if finished:
            break
    Align_Steering_done = True



# start values, gyro reset (2 s, again if not 0) and direction:
# wall closer than 30 cm -> counter clockwise
def Configuration(speed, kp_gyro, kd_gyro, kp_center, kd_center, turn_value, error_ultra, n):
    global Configuration_done, reset_gyro
    Configuration_done=False

    sensors()
    G.Turn_aim = n
    G.ParkingSearch=False
    G.error_ultra = error_ultra
    G.ColorBool=False
    G.KP_Center = kp_center
    G.KD_Gyro = kd_gyro
    G.KP_Gyro = kp_gyro
    G.Speed = speed
    G.TurnValue=turn_value
    G.FinPix = False
    G.MainBool = False

    while True:
        reset_gyro=True
        motors()
        sensors()
        start_time=S.time
        motors()
        while True:
            sensors()
            if secs_since(start_time) >= 2:
                break
            motors()
        if GyroDegrees() == 0:
            break
        motors()
        sensors()

    G.PixyBool = False
    G.Gyro_Angle=0
    G.movedone = True
    G.prepare = False
    G.firstturn = True
    G.startpark = False
    encoder_reset("A")
    encoder_reset("B")
    MediumMotorTime("D", -30, 0.5, True)
    motors()

    while True:
        sensors()
        if motor_done("D"):
            break
        motors()

    G.positionultra = 3
    G.truepositionultra = 3
    G.rate_up = 0.1
    G.ratedown = 0.5
    G.rate_recover = 0
    G.deltathreshold=4
    if inside(0, DistanceCM(), 30):
        G.Clock_Wise = False
        G.Previous_X = 35
        G.Previous_Y = 36
    else:
        G.Clock_Wise = True
        G.Previous_X=-35
        G.Previous_Y = -14
    G.initialLimit=40
    G.limit = 10
    G.firsttime = True
    PlayTone(261.626, 0.1, 100)
    motors()
    Configuration_done = True


# ---------- parallel branches ----------
# in EV3 they were separate threads. here every one makes one step per loop
# and stops by itself (startpark / FinPix)
aleria_done = False
i2c_done = False
ultra_done = False
ultra_stage = 0



# color lines: first line -> slower, second line -> fix odometry and turn
def aleria():
    global aleria_done
    if aleria_done:
        return
    if G.Started:
        r, g, b = ColorSensorRGBValue()
        G.isBlue = r < 120
        G.isRed = r > b + g - 40
        if not G.prepare:
            far_enough = encoder_read("A") >= 300
            if G.Clock_Wise:
                first_line=G.isRed and far_enough
            else:
                first_line = G.isBlue and far_enough
            if first_line:
                G.X1prepare = G.X
                G.Y1prepare = G.Y
                PlayTone(440, 0.1, 100)
                G.prepare = True
                G.Speed = G.firstspeed
        else:
            if G.Clock_Wise:
                second_line = G.isBlue
            else:
                second_line = G.isRed
            if second_line:
                G.X2prepare=G.X
                G.Y2prepare = G.Y
                SetOdometry()
                PlayTone(2093.00, 0.1, 100)
                G.ColorBool=True
                encoder_reset("A")
                G.Speed = G.secspeed
                G.prepare = False
    if G.startpark:
        aleria_done = True

# Pixy values -> PixyBool (do we need to go around the pillar)
def i2c():
    global i2c_done
    if i2c_done:
        return
    G.Signature = S.pixy_signature
    G.Pixy_Y = S.pixy_y
    G.Pixy_X=S.pixy_x
    if S.pixy_y > 10:
        if G.Signature == 1:
            near_wall = G.X > 5 and G.Clock_Wise
        else:
            near_wall = G.X < -5 and not G.Clock_Wise
        if not G.prepare and G.Y >= 10 and near_wall:
            G.limit = 120
        else:
            G.limit = G.initialLimit
        G.PixyBool=inside(G.limit, G.Pixy_Y, 245)
    else:
        G.PixyBool = False
    if G.FinPix:
        i2c_done = True


# ultracontroller -> rotating -> ultrasonic, again and again
def ultra_branch():
    global ultra_done,ultra_stage
    if ultra_done:
        return
    if ultra_stage == 0:
        ultracontroller()
        ultra_stage = 1
    rotating()
    if not rotating_done:
        return
    ultrasonic()
    ultra_stage = 0
    if G.startpark:
        ultra_done = True


def branches():
    aleria()
    i2c()
    ultra_branch()


# ---------- blocks with their own loop ----------
# they wait until finished, but sensors and PID still work inside.
# use them between loops only, not inside another loop
DEG_PER_CM = 9.5495782


# drive(speed, cm, heading, steer)
# speed < 0 = backwards, heading = gyro angle to keep, steer = fixed wheel angle instead of gyro
# stop=False -> no brake at the end, no_limit -> PD without limit (only Start)
def drive(speed, cm, heading=0, steer=None, stop=True, no_limit=False):
    start_a = S.encoder["A"]
    start_b = S.encoder["B"]
    while True:
        sensors()
        i2c()
        MediumMotorUnlimited("A", speed)
        MediumMotorUnlimited("B", speed)
        if steer is None:
            error = G.Gyro_Angle - G.Gyro_Zero - heading
            if speed < 0:
                error = -error
            if no_limit:
                gyro_pd_free(error)
            else:
                gyro0(error)
        else:
            G.aim = steer
        moved = (abs(S.encoder["A"] - start_a) + abs(S.encoder["B"] - start_b)) / 2
        finished = moved > cm * DEG_PER_CM
        if finished and stop:
            MoveTankStop(True)
        motors()
        if finished:
            break


# drive until the gyro comes to angle (+- tolerance)
def drive_to_angle(speed, angle, steer=None, tolerance=5, stop=True, no_limit=False):
    while True:
        sensors()
        i2c()
        MediumMotorUnlimited("A", speed)
        MediumMotorUnlimited("B", speed)
        error=G.Gyro_Angle - G.Gyro_Zero - angle
        if steer is None:
            pd_error = error
            if speed < 0:
                pd_error = -error
            if no_limit:
                gyro_pd_free(pd_error)
            else:
                gyro0(pd_error)
        else:
            G.aim = steer
        finished = inside(-tolerance,error,tolerance)
        if finished and stop:
            MoveTankStop(True)
        motors()
        if finished:
            break


# turn the ultrasonic to 1 / 2 / 3 and wait. where it is now: G.truepositionultra
def turn_ultra(position):
    # if the ultrasonic branch is still turning it, finish that first
    while rotating_stage != 0:
        sensors()
        i2c()
        rotating()
        motors()
    G.positionultra = position
    while True:
        sensors()
        i2c()
        rotating()
        motors()
        if rotating_done:
            break


Start_done = False


# Start block: back out of the start zone, turn back to 0 and go forward
def Start():
    global Start_done
    Start_done = False
    if G.Clock_Wise:
        drive(-15, 26.2, -85, stop=False, no_limit=True)
        drive_to_angle(-10, 0, stop=False, no_limit=True)
        encoder_reset("B")
        drive(15, 10.5, 0, stop=False, no_limit=True)
    else:
        drive(-15, 26.2, 92, stop=False, no_limit=True)
        drive_to_angle(-10, 0, stop=False, no_limit=True)
        encoder_reset("B")
    encoder_reset("A")
    encoder_reset("B")
    Start_done = True


# Wait block
def pause(seconds):
    start_time=S.time
    while True:
        sensors()
        i2c()
        finished=secs_since(start_time) >= seconds
        motors()
        if finished:
            break


def heading():
    return G.Gyro_Angle - G.Gyro_Zero

def tank(speed):
    MediumMotorUnlimited("A", speed)
    MediumMotorUnlimited("B", speed)


def is_red_line():
    r, g, b = ColorSensorRGBValue()
    return r > b + g - 40


# small moves forward and back until the robot is straight
def park_align(small, end):
    encoder_reset("B")
    while True:
        if heading() > 0:
            while True:
                sensors()
                G.aim = 50
                tank(10)
                finished = encoder_read("B") >= 50 or inside(-3, heading(), 3)
                motors()
                if finished:
                    break
            encoder_reset("B")
            while True:
                sensors()
                G.aim=-50
                tank(-10)
                finished = encoder_read("B") <= -50 or inside(-3, heading(), 3)
                motors()
                if finished:
                    break
        else:
            while True:
                sensors()
                G.aim=-50
                tank(8)
                finished = encoder_read("B") >= 30 or inside(-small, heading(), small)
                motors()
                if finished:
                    break
            encoder_reset("B")
            while True:
                sensors()
                G.aim = 50
                tank(-8)
                finished = encoder_read("B") <= -30 or inside(-small, heading(), small)
                motors()
                if finished:
                    break
        if inside(-end, heading(), end):
            break

park_done = False

# parking: drive till the red line, turn the ultrasonic to the wall,
# find the parking zone and park parallel
def park():
    global park_done
    park_done=False
    G.parking = True
    G.KP_Gyro = PARK_GYRO_KP
    G.KD_Gyro=PARK_GYRO_KD

    # counter clockwise
    if not G.Clock_Wise:
        G.FinPix=True
        G.startpark = True
        turn_ultra(3)
        pause(1)
        sensors()
        G.aim=0
        MoveTankDistance(-10, -10, 100, True)
        motors()
        while True:
            sensors()
            finished = motor_done("A") and motor_done("B")
            motors()
            if finished:
                break
        park_align(1, 1)
        MoveTankStop(True)
        G.UltraSound_value=DistanceCM()
        if G.UltraSound_value >= 35:
            drive_to_angle(-10, -90, steer=-50, stop=False)
            drive(-10, (5.2 * G.UltraSound_value - 180) / DEG_PER_CM, -90)
            drive_to_angle(-10, 0, steer=50, stop=False)
        while True:
            sensors()
            tank(-8)
            d9 = DistanceCM()
            gyro0(-heading() + clamp(G.KP_Center * (15 - d9), -30, 30))
            finished=is_red_line()
            if finished:
                MoveTankStop(True)
            motors()
            if finished:
                break

    else:
        while True:
            sensors()
            branches()  # clockwise: here we still need Pixy and odometry
            Autopilot()
            finished = is_red_line()
            if finished:
                MoveTankStop(True)
                G.FinPix=True
                G.startpark = True
            motors()
            if finished:
                break
        turn_ultra(3)
        pause(1)
        PlayTone(440, 0.1, 100)
        drive(G.Speed, 20.9, 90) # 200 deg in EV3
        PlayTone(440, 0.1, 100)
        drive(-10, 0)
        drive_to_angle(-10, 180, tolerance=3, stop=False)
        PlayTone(440, 0.1, 100)
        G.UltraSound_value = DistanceCM()
        if G.UltraSound_value >= 35:
            drive_to_angle(-15, 90, steer=-50, stop=False)
            PlayTone(440, 0.1, 100)
            drive(-15,(5.2 * G.UltraSound_value - 180) / DEG_PER_CM,90)
            PlayTone(440, 0.1, 100)
            drive_to_angle(-15,180,steer=50,stop=False)
        encoder_reset("B")
        PlayTone(440, 0.1, 100)
        while True:
            sensors()
            tank(-15)
            d20 = DistanceCM()
            gyro0(-(heading() - 180) + clamp(G.KP_Center * (15 - d20), -30, 30))
            finished = encoder_read("B") <= -100
            if finished:
                G.Gyro_Zero=G.Gyro_Zero + 180
                MoveTankStop(True)
            motors()
            if finished:
                break

    # along the wall, 26 cm from it
    encoder_reset("B")
    while True:
        sensors()
        tank(7)
        d22 = DistanceCM()
        h = heading()
        gyro0(h - clamp(2 * (abs(dcos(h) * d22) - 26), -45, 45))
        finished = encoder_read("B") >= 300
        motors()
        if finished:
            break
    PlayTone(440, 0.1, 100)

    # check the angle by the wall, two times
    for i in range(2):
        encoder_reset("B")
        d24=DistanceCM()
        G.UltraSound_value = d24
        while True:
            sensors()
            tank(6)
            gyro0(heading())
            finished = encoder_read("B") >= 200
            if finished:
                d26=DistanceCM()
                G.Gyro_Zero = G.Gyro_Zero + dasin((d26 - d24) / 20.943)
                PlayTone(2093.00, 0.1, 100)
            motors()
            if finished:
                break

    # look for the parking place (closer than 10 cm), two times
    for i in range(2):
        encoder_reset("B")
        while True:
            sensors()
            tank(7)
            d42 = DistanceCM()
            gyro0(heading() - clamp(6 * (d42 - 26), -15, 15))
            finished = encoder_read("B") >= 150 and d42 < 10
            motors()
            if finished:
                break
        PlayTone(440, 0.1, 50)

    PlayTone(440, 0.1, 50)
    G.Gyro_Zero=G.Gyro_Angle
    drive(7, 10.5)
    PlayTone(440, 0.1, 100)
    drive(-9, 27.8, -45)  # backwards into the parking place
    PlayTone(440, 0.1, 100)
    drive_to_angle(6, 0, tolerance=3) # straight inside
    PlayTone(440, 0.1, 100)
    park_done=True


# =============== main program (run2026) ===============
if PRINT_MS > 0:
    print(CLS, end="")

Align_Steering()
Configuration(SPEED, GYRO_KP, GYRO_KD, CENTER_KP, 0, TURN_VALUE, 10, 45)

Start()

# after Start
G.Started = True
G.firstspeed = FIRST_SPEED
G.secspeed = SECOND_SPEED
MoveTankStop(False)

# 3 laps = 12 turns: Autopilot until the color line, then Turn
while True:
    while True:
        sensors()
        branches()
        Autopilot()
        motors()
        if G.ColorBool:
            break
    Turn()
    if G.TurnsCount == 12:
        break

# to the parking zone and stop
while True:
    sensors()
    branches()
    Autopilot()
    if G.Clock_Wise:
        arrived = G.Y > 18
    else:
        arrived=G.Y > -16
    if arrived:
        MoveTankStop(True)
    motors()
    if arrived:
        break

# Wait 1 s
t0 = S.time
while True:
    sensors()
    branches()
    motors()
    if secs_since(t0) >= 1:
        break

park()

# finished, PID keeps the wheels straight
while True:
    sensors()
    branches()
    motors()
