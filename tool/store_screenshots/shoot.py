"""截取应用商店原始截图。

用法：shoot.py --app Runner.app --fixtures 目录 --out 目录 [--device iphone ...] [--locale en ...] [--only 05 ...]
目录结构：<fixtures>/fixture-<locale>，输出到 <out>/<locale>/<device>/<序号-屏幕>.png。
"""
import argparse
import contextlib
import pathlib
import subprocess
import sys
import time
from dataclasses import dataclass, field

import simulator
from simulator import Maestro, simctl

# 宽屏的侧边导航没有无障碍文本，只能按坐标（pt）点。
RAIL = {"library": "40,71", "saved_tab": "40,202"}


@dataclass(frozen=True)
class Device:
    simulator: str
    device_type: str
    size: tuple[int, int]
    # 复述的段落时长：屏幕越高取得越长，正文才填得满。
    segment: str = "20s"
    rail: dict[str, str] = field(default_factory=dict)
    # 以下仅 iPhone Duo 使用：要截的屏幕，以及截图时是否展开。
    display: str | None = None
    unfolded: bool = False


DEVICES = {
    "iphone": Device("Shot iPhone 18 Pro", "iPhone-18-Pro", (1206, 2622)),
    "ipad": Device("Shot iPad Pro 13", "iPad-Pro-13-inch-M5-12GB", (2064, 2752), segment="45s", rail=RAIL),
    "duo-outer": Device("Shot iPhone Duo", "iPhone-Duo", (1398, 2034), display="LCD"),
    # 展开后的自然握持方向是横屏。
    "duo-inner": Device("Shot iPhone Duo", "iPhone-Duo", (2853, 2007), segment="30s", display="LCD-1", unfolded=True),
}
DEVICE_HUB = "/Applications/Xcode.app/Contents/Applications/DeviceHub.app"
VIDEO = "Ordering Coffee Like a Local"
AUDIO = "The Art of Small Talk"
LABELS = {
    "en": {"library": "Library", "saved_tab": "Saved\\\\s+Tab", "travel": "Travel English", "daily": "Daily Conversations",
           "intensive": "Listen sentence by sentence", "continue": "Continue practicing", "start": "Start Practicing",
           "unclear": "Unclear", "recording": "Recording", "words": "Saved Words", "answer": "Show answer",
           "free": "Listen Your Way", "vocabulary": "Vocabulary", "calendar": "learning calendar"},
    "zh": {"library": "资源库", "saved_tab": "收藏\\\\s+第", "travel": "旅行英语", "daily": "日常对话",
           "intensive": "逐句精听", "continue": "继续学习", "start": "开始练习",
           "unclear": "听不太懂", "recording": "录音中", "words": "收藏词汇", "answer": "查看答案",
           "free": "随心听", "vocabulary": "词汇", "calendar": "学习日历"},
}


def tap(text, prefix=""):
    """按无障碍文本点击；文本常与其他内容合并成多行，所以按包含匹配。"""
    return f'- tapOn: "{prefix}{text}[\\\\s\\\\S]*"\n'


def switch_tab(t, tab):
    if tab in t["rail"]:
        return f'- tapOn:\n    point: "{t["rail"][tab]}"\n'
    return tap(t[tab])


ANY = "[\\\\s\\\\S]*"


def open_item(t, collection, title):
    return switch_tab(t, "library") + tap(t[collection]) + tap(title)


# (文件名, 导航步骤, 截图前等待秒数)
SCREENS = [
    ("01-library", lambda t: switch_tab(t, "library"), 2),
    ("02-learning-plan", lambda t: open_item(t, "daily", AUDIO), 2),
    ("03-study", lambda t: wait_for(t["words"]), 1),
    ("04-intensive-listening", lambda t: open_item(t, "travel", VIDEO) + tap(t["intensive"])
     + tap(t["start"]) + tap(t["unclear"]), 2),
    ("05-listen-and-repeat", lambda t: open_item(t, "travel", VIDEO) + tap(t["continue"])
     + tap(t["start"]) + wait_for(t["recording"]), 1),
    ("06-retell", lambda t: open_item(t, "daily", AUDIO) + tap(t["continue"])
     + tap("10s") + tap(t["segment"]) + tap(t["start"]) + wait_for(t["recording"]), 1),
    ("07-saved", lambda t: switch_tab(t, "saved_tab") + tap(t["vocabulary"], prefix=ANY), 2),
    ("08-flashcard", lambda t: tap(t["words"]) + tap(t["answer"]), 2),
    ("09-free-listening", lambda t: open_item(t, "travel", VIDEO) + tap(t["free"]), 4),
    ("10-calendar", lambda t: tap(t["calendar"], prefix=ANY), 2),
]

# 横屏时视频与字幕左右分栏，只在 iPad 上加截一张。
LANDSCAPE_SCREENS = [
    ("11-intensive-listening-landscape", lambda t: "- setOrientation: LANDSCAPE_LEFT\n" + SCREENS[3][1](t), 2),
]


def wait_for(text):
    return f'- extendedWaitUntil:\n    visible: "{ANY}{text}{ANY}"\n    timeout: 90000\n'


def capture(udid, path, size, display):
    """截图并去掉透明通道（App Store Connect 不接受），再核对尺寸。"""
    path.parent.mkdir(parents=True, exist_ok=True)
    raw = path.with_suffix(".raw.png")
    simctl("io", udid, "screenshot", *([f"--display={display}"] if display else []), raw)
    # 模拟器会在某个角上留下 4 像素见方的黑点（位置随方向变），四角都用旁边的像素盖掉。
    clean = ("split=5[m][a][b][c][d];[a]crop=4:4:4:0[a1];[b]crop=4:4:iw-8:0[b1];"
             "[c]crop=4:4:4:ih-4[c1];[d]crop=4:4:iw-8:ih-4[d1];"
             "[m][a1]overlay=0:0:format=gbrp[m1];[m1][b1]overlay=W-4:0:format=gbrp[m2];"
             "[m2][c1]overlay=0:H-4:format=gbrp[m3];[m3][d1]overlay=W-4:H-4:format=gbrp")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", raw, "-vf", clean, "-pix_fmt", "rgb24", path], check=True)
    raw.unlink()
    info = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", "-g", "hasAlpha", path],
                          capture_output=True, text=True, check=True).stdout.split()
    actual = int(info[info.index("pixelWidth:") + 1]), int(info[info.index("pixelHeight:") + 1])
    if actual != size or info[info.index("hasAlpha:") + 1] != "no":
        raise RuntimeError(f"{path.name} 不合规：{actual}，要求 {size} 且无透明通道")


def set_posture(posture):
    """展开（Open）或合上（Closed）iPhone Duo。"""
    result = subprocess.run(["osascript", pathlib.Path(__file__).with_name("duo_posture.applescript"), posture],
                            capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(result.stderr.strip())


def shoot(key, locale, args):
    device = DEVICES[key]
    labels = {**LABELS[locale], "segment": device.segment, "rail": device.rail}
    udid = simulator.ensure_device(device.simulator, device.device_type)
    simulator.boot(udid, locale)
    simulator.install(udid, args.app, args.fixtures / f"fixture-{locale}", locale)
    if device.display:
        subprocess.run(["open", "-g", DEVICE_HUB], check=True)
        time.sleep(8)
    maestro = Maestro(udid)
    failed = []
    try:
        for screen, steps, delay in SCREENS + (LANDSCAPE_SCREENS if device.rail else []):
            if args.only and screen[:2] not in args.only:
                continue
            landscape = screen.endswith("-landscape")
            try:
                if device.display:
                    # Maestro 点不到内屏，所以一律在外屏导航，内屏截图前再展开，App 会停在同一页。
                    set_posture("Closed")
                    time.sleep(3)
                # 每屏都从冷启动开始，互不影响。
                simctl("terminate", udid, simulator.BUNDLE, check=False)
                simctl("launch", udid, simulator.BUNDLE)
                time.sleep(9)
                maestro.run(steps(labels))
                if device.unfolded:
                    set_posture("Open")
                time.sleep(max(delay, 2.5) if device.unfolded else delay)
                size = device.size[::-1] if landscape else device.size
                capture(udid, args.out / locale / key / f"{screen}.png", size, device.display)
                print(f"✓ {locale}/{key}/{screen}", flush=True)
            except RuntimeError as error:
                failed.append(f"{locale}/{key}/{screen}")
                print(f"✗ {locale}/{key}/{screen}: {error}", flush=True)
            finally:
                if landscape:
                    # 模拟器已经断开时恢复方向也会失败，不能因此中断后面的设备。
                    with contextlib.suppress(RuntimeError):
                        maestro.run("- setOrientation: PORTRAIT")
    finally:
        maestro.close()
    return failed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=pathlib.Path, required=True)
    parser.add_argument("--fixtures", type=pathlib.Path, required=True)
    parser.add_argument("--out", type=pathlib.Path, required=True)
    parser.add_argument("--device", nargs="+", choices=DEVICES, default=list(DEVICES))
    parser.add_argument("--locale", nargs="+", choices=LABELS, default=list(LABELS))
    parser.add_argument("--only", nargs="+", help="只重截这些序号，如 05 06")
    args = parser.parse_args()
    # 各语言的封面相同，取一份即可。
    simulator.serve_covers(next(args.fixtures.glob("fixture-*/collection_covers")))
    failed = [item for device in args.device for locale in args.locale for item in shoot(device, locale, args)]
    if failed:
        sys.exit("未完成：" + ", ".join(failed))


if __name__ == "__main__":
    main()
