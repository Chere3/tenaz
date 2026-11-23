"""Live Kokoro-82M helper for Tenaz's Practice voice (docs/design/practice.md §4).

The app starts it once (`uv run --frozen --project <tts dir> python serve.py --out <dir>`) and keeps it
alive. Protocol, one JSON object per line:

    stdout first: {"ready": true} or {"ready": false, "error": "..."} (then it exits)
    stdin:  {"id": 7, "text": "Sure, tell me more.", "voice": "af_heart", "speed": 0.95}
    stdout: {"id": 7, "path": "<out>/<sha256>.wav", "seconds": 1.7, "cached": false, "took": 0.5}
            {"id": 7, "error": "..."}

Files are cached by sha256(model|voice|speed|text). Never downloads anything: when the model is not in
$TENAZ_KOKORO_DIR, ~/.cache/tenaz/kokoro or ~/.jarvis/models/kokoro it reports not ready, and the app
uses the system voice. Exits when stdin closes (the app quit).
"""

import argparse
import hashlib
import json
import os
import sys
import time
from pathlib import Path

MODEL = "kokoro-v1.0"
FILES = ("kokoro-v1.0.onnx", "voices-v1.0.bin")


def model_dir():
    candidates = [os.environ.get("TENAZ_KOKORO_DIR"), "~/.cache/tenaz/kokoro", "~/.jarvis/models/kokoro"]
    for c in candidates:
        if c and all((Path(c).expanduser() / f).exists() for f in FILES):
            return Path(c).expanduser()
    return None


def emit(obj):
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()


def key(voice, speed, text):
    return hashlib.sha256(f"{MODEL}|{voice}|{speed:.2f}|{text}".encode("utf-8")).hexdigest()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--threads", type=int, default=4)
    a = p.parse_args()
    out = a.out.expanduser()
    out.mkdir(parents=True, exist_ok=True)

    d = model_dir()
    if d is None:
        emit({"ready": False, "error": "kokoro model not found"})
        return 1
    try:
        import onnxruntime as rt
        import soundfile as sf
        from kokoro_onnx import Kokoro

        opts = rt.SessionOptions()
        opts.intra_op_num_threads = a.threads
        opts.inter_op_num_threads = 1
        session = rt.InferenceSession(str(d / FILES[0]), sess_options=opts, providers=["CPUExecutionProvider"])
        kokoro = Kokoro.from_session(session, str(d / FILES[1]))
        kokoro.create("Hi.", voice="af_heart", speed=1.0, lang="en-us")  # warm the graph
    except Exception as e:
        emit({"ready": False, "error": repr(e)})
        return 1
    emit({"ready": True})

    for raw in sys.stdin:
        raw = raw.strip()
        if not raw:
            continue
        rid = None
        try:
            req = json.loads(raw)
            rid = req.get("id")
            text = req["text"].strip()
            voice = req.get("voice") or "af_heart"
            speed = float(req.get("speed", 0.95))
            path = out / f"{key(voice, speed, text)}.wav"
            start = time.monotonic()
            if path.exists():
                emit({"id": rid, "path": str(path), "seconds": sf.info(str(path)).duration, "cached": True, "took": 0})
                continue
            lang = "en-gb" if voice.startswith("b") else "en-us"
            samples, rate = kokoro.create(text, voice=voice, speed=speed, lang=lang)
            tmp = path.with_suffix(".part.wav")
            sf.write(str(tmp), samples, rate)
            tmp.replace(path)
            emit({"id": rid, "path": str(path), "seconds": len(samples) / rate, "cached": False,
                  "took": round(time.monotonic() - start, 3)})
        except Exception as e:  # one bad line must not kill the helper
            emit({"id": rid, "error": repr(e)})
    return 0


if __name__ == "__main__":
    sys.exit(main())
