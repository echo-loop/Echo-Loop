"""生成截图用的语音、合集封面和短视频（全部自制，无第三方素材）。

python3 tool/store_screenshots/build_media.py <输出目录>
依赖：macOS say、ffmpeg、Google Chrome（无界面渲染封面）。
"""
import json
import pathlib
import re
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[1]
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
VOICES = ["Samantha", "Daniel"]


def run(*args):
    subprocess.run([str(a) for a in args], check=True, capture_output=True)


def duration(path):
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(path)],
        check=True, capture_output=True, text=True)
    return float(out.stdout)


def speech(sentences, total, target, voice):
    """逐句合成并放到各自的时间点；超出句长时加速，保证和字幕对齐。"""
    with tempfile.TemporaryDirectory() as tmp:
        inputs, filters = [], []
        for i, (start, end, text) in enumerate(sentences):
            clip = pathlib.Path(tmp) / f"{i}.aiff"
            run("say", "-v", voice, "-o", clip, text)
            speed = max(1.0, duration(clip) / (end - start))
            inputs += ["-i", clip]
            filters.append(f"[{i}]atempo={speed:.4f},adelay={int(start * 1000)}[a{i}]")
        mix = "".join(f"[a{i}]" for i in range(len(sentences)))
        graph = ";".join(filters) + f";{mix}amix=inputs={len(sentences)}:normalize=0,apad[out]"
        run("ffmpeg", "-y", *inputs, "-filter_complex", graph, "-map", "[out]",
            "-t", total, "-ar", 24000, "-ac", 1, target)


def demo_audios():
    """从 demo_content.dart 读取句子时间轴，避免复制一份文案。"""
    source = (ROOT / "lib/data/demo_content.dart").read_text()
    source = source[source.index("const demoAudios"):source.index("const demoSavedWords")]
    result = []
    for block in source.split("DemoAudioMeta(")[1:]:
        total = int(re.search(r"durationSeconds: (\d+)", block).group(1))
        rows = re.findall(r"DemoSentence\(\s*([\d.]+),\s*([\d.]+),\s*'((?:\\.|[^'\\])*)'", block)
        result.append((total, [(float(a), float(b), t.replace("\\'", "'")) for a, b, t in rows]))
    return result


def render(html, width, height, target):
    with tempfile.TemporaryDirectory() as tmp:
        page = pathlib.Path(tmp) / "page.html"
        shot = pathlib.Path(tmp) / "shot.png"
        page.write_text(f"<meta charset=utf-8><style>*{{margin:0}}body{{overflow:hidden}}</style>{html}")
        run(CHROME, "--headless=new", f"--user-data-dir={tmp}/profile", "--hide-scrollbars",
            "--force-device-scale-factor=1", f"--window-size={width},{height}",
            f"--screenshot={shot}", page.as_uri())
        run("ffmpeg", "-y", "-i", shot, "-vf", f"crop={width}:{height}:0:0", "-q:v", 2, target)


def main():
    out = pathlib.Path(sys.argv[1]).resolve()
    (out / "covers").mkdir(parents=True, exist_ok=True)
    for i, (total, sentences) in enumerate(demo_audios()):
        speech(sentences, total, out / f"audio_{i + 1}.wav", VOICES[i % 2])
    for svg in sorted((HERE / "art").glob("cover_*.svg")):
        render(svg.read_text(), 1024, 1024, out / "covers" / f"{svg.stem[6:]}.jpg")

    video = json.loads((HERE / "content.json").read_text())["video"]
    render((HERE / "art/cafe.svg").read_text(), 1920, 1080, out / "cafe.png")
    speech(video["sentences"], 35, out / "cafe.wav", "Samantha")
    run("ffmpeg", "-y", "-loop", 1, "-framerate", 30, "-i", out / "cafe.png", "-i", out / "cafe.wav",
        "-vf", "scale=3840:-1,zoompan=z='1+0.0001*on':x='iw/2-iw/zoom/2':y='ih/2-ih/zoom/2':d=1:s=1920x1080:fps=30",
        "-t", 35, "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-movflags", "+faststart",
        out / "cafe.mp4")


if __name__ == "__main__":
    main()
