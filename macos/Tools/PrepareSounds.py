from pathlib import Path
import math
import random
import struct
import wave

RATE = 24000
OUT = Path(__file__).resolve().parents[1] / "Resources/sounds"
RNG = random.Random(3675)

def oscillator(frequency, t):
    return math.sin(math.tau * frequency * t)

def struck(t, frequencies, decays, weights):
    if t < 0:
        return 0.0
    return sum(weight * oscillator(freq, t) * math.exp(-decay * t)
               for freq, decay, weight in zip(frequencies, decays, weights))

def wood(t):
    return struck(t, [357, 908, 1422, 2611], [42, 72, 115, 155], [1, .48, .19, .1]) + RNG.uniform(-1, 1)*.26*math.exp(-220*t)

def water(t):
    note = 528*t + 1600*(1-math.exp(-18*t))/18
    bubble = math.sin(math.tau*note) * (1-math.exp(-170*t))*math.exp(-21*t)
    return bubble + .19*struck(t-.12, [890, 1280], [63, 92], [1, .2])

def ceramic(t):
    return struck(t, [1151, 2379, 3136, 4530], [8, 19, 31, 60], [1, .27, .12, .08]) + .42*struck(t-.18,[925,1822,2902],[10,21,36],[1,.25,.17])

def harp_voice(t, fundamental):
    if t < 0:
        return 0.0
    return sum((1 if i%2 else -.4)*oscillator(fundamental*i*(1+.00026*i*i),t)*math.exp(-(3+.81*i)*t)/(i*i)
               for i in range(1,9))

def harp(t):
    return .6*harp_voice(t,329.63)+.48*harp_voice(t-.08,392)+.42*harp_voice(t-.15,523.25)

def bowl(t):
    envelope=(1-math.exp(-45*t))*math.exp(-2.5*t)
    beating=1+.15*math.sin(math.tau*4.3*t)
    return envelope*beating*(oscillator(220,t)+.37*oscillator(515,t)+.19*oscillator(872,t)+.1*oscillator(1201,t))

def write(name, shape, duration):
    values=[]
    for index in range(int(duration*RATE)):
        t=index/RATE
        fade=min(1,t/.006,max(0,(duration-t)/.055))
        values.append(shape(t)*fade)
    peak=max(1e-6,max(abs(x) for x in values))
    payload=b"".join(struct.pack("<h",round(x/peak*14200)) for x in values)
    with wave.open(str(OUT/f"{name}.wav"),"wb") as target:
        target.setparams((1,2,RATE,0,"NONE","not compressed"))
        target.writeframes(payload)

if __name__=="__main__":
    OUT.mkdir(parents=True,exist_ok=True)
    for name,shape,duration in [
        ("wood",wood,.42),("water",water,.54),("ceramic",ceramic,.86),("harp",harp,1.07),("bowl",bowl,1.35),
    ]:
        write(name,shape,duration)
