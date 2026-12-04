#!/usr/bin/env python3
import math
import os
import struct
import wave

root = os.path.join(os.path.dirname(__file__), "..", "demo-media")
os.makedirs(root, exist_ok=True)
rate = 44100


def write(path, samples):
    with wave.open(path, "w") as handle:
        handle.setnchannels(1)
        handle.setsampwidth(2)
        handle.setframerate(rate)
        frames = bytearray()
        for sample in samples:
            value = max(-32767, min(32767, int(sample * 32767)))
            frames += struct.pack("<h", value)
        handle.writeframes(frames)


notes = [196.00, 246.94, 293.66, 329.63, 392.00, 329.63, 293.66, 246.94, 196.00]
pluck = []
for freq in notes:
    count = int(rate * 0.42)
    for index in range(count):
        t = index / rate
        envelope = math.exp(-t * 4.4) * (1 - math.exp(-t * 70))
        tone = math.sin(2 * math.pi * freq * t)
        tone += 0.34 * math.sin(2 * math.pi * freq * 2 * t)
        tone += 0.12 * math.sin(2 * math.pi * freq * 3 * t)
        pluck.append(tone * envelope * 0.55)
write(os.path.join(root, "木琴.wav"), pluck)

drone = []
for index in range(rate * 7):
    t = index / rate
    envelope = 0.5 - 0.5 * math.cos(2 * math.pi * t / 7)
    tone = math.sin(2 * math.pi * 110 * t)
    tone += 0.42 * math.sin(2 * math.pi * 164.81 * t)
    tone += 0.18 * math.sin(2 * math.pi * 220 * t + math.sin(t * 0.6))
    drone.append(tone * envelope * 0.34)
write(os.path.join(root, "低鸣.wav"), drone)
print("audio ready")
