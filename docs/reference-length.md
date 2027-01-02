# How much audio a voice needs

The meter on the page of a voice's recordings changes its advice at two amounts of clean speech: **5 seconds** as the
minimum and **12 seconds** as the best. The engine holds both (`voices.py`) and sends them to the apps.

## Measurement

`VoxCPM2-8bit`, generated the way the engine does it (the reference with its transcript), four
English speakers from LibriTTS dev-clean (CC BY 4.0), two sentences each. Similarity is the cosine of
WeSpeaker ResNet34-LM embeddings between the output and held-out audio of the same speaker. Real
audio of one speaker scores 0.65 to 0.86 against itself and 0.06 to 0.15 against other people.

| Reference | Mean similarity | Worst output | Time per sentence |
|---|---|---|---|
| 2 s | 0.63 | 0.44 | 8.2 s |
| 3 s | 0.67 | 0.52 | 7.3 s |
| 5 s | 0.75 | 0.68 | 8.9 s |
| 8 s | 0.75 | 0.68 | 9.2 s |
| 12 s | 0.76 | 0.69 | 10.6 s |
| 18 s | 0.76 | 0.66 | 12.5 s |
| 30 s | 0.76 | 0.70 | 17.5 s |

Every output said the target words correctly. Times are on an M2 with 16 GB that was doing other
work, with the reference encoded each time.

The model's authors suggest [5 to 30 seconds](https://voxcpm.readthedocs.io/en/latest/usage_guide.html),
and [5 to 15 for the best result](https://openbmb.cn/docs/en/models/voxcpm/voxcpm-2/deploy).

## Limits of this evidence

Four speakers and English only. Not measured: Vietnamese or other languages, microphone or phone
recordings, noisy audio, style mode, the 4-bit and full models, and listening by people. "12 s" is a
safe choice inside a flat range, not a sharp optimum.
