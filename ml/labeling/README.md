# Labeling Arkansas drives

Goal: a labeled test set (and later training set) of real Arkansas roads in the format `ml/eval_arkansas.py` and `ml/train_multi.py` read. Everything here uses Python's standard library plus ffmpeg, so it runs on a Mac with no GPU.

## One-time setup (macOS)

```bash
brew install ffmpeg
python3 -m venv .venv && source .venv/bin/activate
pip install pillow numpy          # only for the duplicate-frame check
```

## 1. Extract frames

```bash
python3 ml/labeling/extract_frames.py ~/Movies/ride1.mov ~/Movies/ride2.mp4 \
    --out ml/data/arkansas/frames --every 2
# with a GPX track (for example a phone logger) so each frame gets a position:
python3 ml/labeling/extract_frames.py ride1.mov --out ml/data/arkansas/frames --gpx ride1.gpx
```

- One candidate frame every `--every` seconds (default 2), downscaled to 1280 px wide. iPhone rotation metadata is applied by ffmpeg.
- A frame is dropped when its 32x18 grayscale differs from the last kept frame by less than `--dedupe-threshold` (default 4.0 on a 0-255 scale). That removes stopped-at-a-light runs. `--dedupe-threshold 0` keeps everything.
- `ml/data/arkansas/frames/frames.csv` records `image, video, t_sec, abs_time, lat, lon, gps_source`. `abs_time` is the video's `creation_time` tag plus `t_sec`; for iPhone files that tag is when recording started. Check one frame against a known stop before trusting it for GPX matching.
- GPS: `gps_source=gpx` means interpolated from your track (gaps over 10 s are left blank). `video_start_only` means the single point stored in an iPhone file's location tag, which is where recording began and not a track.
- Re-running skips any video whose folder already holds frames.

## 2. Label

```bash
python3 ml/labeling/label_server.py --frames ml/data/arkansas/frames --camera dash
# open http://127.0.0.1:8765
```

The dashed blue box on each frame is the lower-center crop the phone gives the network: judge the road inside it.

| Head | Keys |
|---|---|
| Material | `1` paved, `2` unpaved, `3` cant_tell |
| Friction appearance | `q` dry, `w` wet, `e` water, `r` snow_ice, `t` cant_tell |
| Unevenness | `a` smooth, `s` slight, `d` severe, `f` cant_tell |
| Conditions (for the per-condition report) | `l` lighting (day/dusk/night/glare), `k` weather (clear/overcast/rain/fog/snow), `c` camera (dash/phone/other), `o` road (highway/city/rural/gravel) |
| Navigate | `Enter` save and next, `Backspace` back, `x` skip frame, `z` clear heads, `n` next unlabeled, `E` export |

Rules that matter for honest numbers:

- A head you do not set is saved as `unknown` and is **masked**, not counted as cant_tell. Use `cant_tell` only when the crop is not a readable road (a truck bumper, a dark tunnel).
- Pressing a set key again clears that head. Heads and conditions are copied from the previous frame and shown in orange; press the key (or Enter) after checking. Do not hold Enter.
- Label friction from what the road looks like, not the weather outside: dry road in the rain shadow of an overpass is dry.
- Unevenness: smooth, slight (patches, rough chip seal), severe (potholes, washboard). Leave it blank for gravel if you cannot tell, as RSCD does.
- `--shuffle` randomizes the order. Use it when labeling a test set so the first N frames are not all one drive.

Labels are appended to `ml/data/arkansas/frames/labels.jsonl` on every save. Close the tab, kill the server, restart: it resumes at the first unlabeled frame, and the last line for an image wins. The server listens on 127.0.0.1 only.

## 3. Export

```bash
python3 ml/labeling/label_server.py --frames ml/data/arkansas/frames --export
```

Writes `labels.csv` next to the frames: `image, material, friction, uneven, group, crop, lighting, weather, camera, road, video, t_sec, lat, lon, note`. `group` is the source video; the evaluation resamples whole videos when it computes confidence intervals, and the trainer holds out whole videos for validation. `crop` is `dash`, so scripts apply the same lower-center crop as the phone.

## 4. Use it

```bash
python3 ml/datasets.py summary manifest=ml/data/arkansas/frames/labels.csv   # counts per head
python3 ml/eval_arkansas.py --labels ml/data/arkansas/frames/labels.csv \
    --checkpoint ml/runs/multi.pt --out docs/results/arkansas-eval
```

Keep test drives and training drives separate: label a drive as a test drive or add it to training, never both. Record the drive date, route, and weather in your own notes; this tool stores only what is on this page.
