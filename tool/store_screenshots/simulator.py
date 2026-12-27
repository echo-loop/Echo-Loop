"""模拟器准备与 Maestro 操作的公共部分。"""
import contextlib
import functools
import http.server
import json
import pathlib
import plistlib
import sqlite3
import subprocess
import threading
import time

BUNDLE = "top.echo-loop"
# 学习页顶部的运营横幅；服务端上新后把新的 id 加进来，否则会出现在截图里。
BANNERS = ["early-bird-offer-v1", "join-community-v1"]
GUIDE_FLOWS = [
    "library_create_collection", "collection_detail_upload", "collection_detail_audio_list",
    "learning_plan_no_transcript", "learning_plan_with_transcript", "learning_plan_pause_learning",
    "retell_briefing_skip", "study_stats_streak", "favorites_tabs_overview",
    "favorites_sentences_review", "favorites_vocabulary_review",
    "intensive_listen_annotation_actions", "sentence_annotation_tour", "sentence_tile_tour",
    "subtitle_editor_sentence_actions",
]


def simctl(*args, check=True):
    result = subprocess.run(["xcrun", "simctl", *map(str, args)], capture_output=True, text=True)
    if check and result.returncode:
        raise RuntimeError(f"simctl {' '.join(map(str, args))}: {result.stderr.strip()}")
    return result.stdout.strip()


def ensure_device(name, device_type):
    """按名称复用截图专用模拟器，没有则用最新的 iOS 运行时创建。"""
    for devices in json.loads(simctl("list", "-j", "devices", "available"))["devices"].values():
        for device in devices:
            if device["name"] == name:
                return device["udid"]
    type_id = f"com.apple.CoreSimulator.SimDeviceType.{device_type}"
    # iPhone Duo 有单独的运行时，要按支持的机型挑选。
    runtimes = [r for r in json.loads(simctl("list", "-j", "runtimes"))["runtimes"]
                if r["isAvailable"] and any(t["identifier"] == type_id for t in r["supportedDeviceTypes"])]
    if not runtimes:
        raise RuntimeError(f"没有支持 {device_type} 的模拟器运行时，见 README.md")
    runtime = max(runtimes, key=lambda r: tuple(map(int, r["version"].split("."))))
    return simctl("create", name, type_id, runtime["identifier"])


def boot(udid, locale):
    """只保留这一台模拟器：同时开着多台时 Maestro 会连错设备。"""
    for devices in json.loads(simctl("list", "-j", "devices", "booted"))["devices"].values():
        for device in devices:
            if device["udid"] != udid and device["name"].startswith("Shot "):
                simctl("shutdown", device["udid"], check=False)
    _start(udid)
    if _configure_system(udid, locale):
        # 系统语言和多任务模式重启后才生效。
        simctl("shutdown", udid)
        _start(udid)
    simctl("ui", udid, "appearance", "light")
    simctl("status_bar", udid, "override", "--time", "9:41", "--dataNetwork", "wifi", "--wifiMode", "active",
           "--wifiBars", 3, "--cellularMode", "active", "--cellularBars", 4,
           "--batteryState", "discharging", "--batteryLevel", 100, check=False)


def _configure_system(udid, locale):
    """系统语言跟随截图语言（iPad 状态栏会显示日期），iPad 用全屏 App 模式去掉窗口拖柄。"""
    language, region = ("zh-Hans-CN", "zh_CN") if locale == "zh" else ("en-US", "en_US")
    if simctl("spawn", udid, "defaults", "read", "-g", "AppleLocale", check=False) == region:
        return False
    simctl("spawn", udid, "defaults", "write", "-g", "AppleLanguages", "-array", language)
    simctl("spawn", udid, "defaults", "write", "-g", "AppleLocale", "-string", region)
    for key in ("SBChamoisWindowingEnabled", "SBMedusaMultitaskingEnabled"):
        simctl("spawn", udid, "defaults", "write", "com.apple.springboard", key, "-bool", "false")
    return True


def _start(udid):
    # 新装运行时的首次冷启动可能超时，重试即可。
    for attempt in range(3):
        simctl("boot", udid, check=False)
        try:
            simctl("bootstatus", udid, "-b")
            break
        except RuntimeError:
            if attempt == 2:
                raise


def mark_refreshed(database):
    """播客和网盘合集视为刚刷新过，否则超过一小时 App 会去后台刷新，合集上显示「刷新失败」。"""
    with contextlib.closing(sqlite3.connect(database)) as db:
        db.execute("UPDATE collections SET podcast_last_refreshed_at=? WHERE podcast_last_refreshed_at IS NOT NULL",
                   (int(time.time()),))
        db.commit()


def install(udid, app, fixture, locale):
    """重装 App，写入演示数据和偏好，使其跳过问卷、引导并直接进入演示模式。"""
    simctl("terminate", udid, BUNDLE, check=False)
    simctl("uninstall", udid, BUNDLE, check=False)
    simctl("install", udid, app)
    simctl("privacy", udid, "grant", "microphone", BUNDLE)
    data = pathlib.Path(simctl("get_app_container", udid, BUNDLE, "data"))
    support = data / "Library/Application Support"
    support.mkdir(parents=True, exist_ok=True)
    subprocess.run(["rsync", "-a", f"{fixture}/", f"{support}/"], check=True)
    for database in support.glob("*.db"):
        mark_refreshed(database)
    prefs = {
        "demo_mode": True, "locale": "zh-CN" if locale == "zh" else "en", "native_language": "zh-CN",
        "theme_mode": "light", "guide_enabled": False, "first_launch_done": True,
        "analytics_consent": False, "bundled_example_installed": True,
        "onboarding_completed_at_ms": int(time.time() * 1000), "onboarding_uploaded_v1": True,
        # 视为刚同步过，避免演示用的共享合集触发后台同步。
        "community_collection_last_sync_at_v2": int(time.time() * 1000),
        "learning_daily_goal_minutes": 40, "learning_show_study_recommendation": False,
        # 未登录时收藏会弹登录提示，因此点「听不懂」不触发自动收藏。
        "learning_auto_favorite_on_cant_understand": False,
        "favorite_review_settings_v1": json.dumps({
            "hasShownAutoAdvancePrompt": True, "order": "dueAt", "autoShowAiLookup": True,
            "autoPlayFront": False, "autoPlayBack": False}),
        "learning_auto_show_ai_translation": True, "learning_auto_show_ai_sense_groups": True,
        "learning_auto_show_ai_analysis": True, "learning_unclear_auto_save_reminder_shown": True,
        "learning_retell_auto_playback_prompt_shown": True,
        "learning_listen_and_repeat_auto_playback_prompt_shown": True,
        **{f"study_tab_banner_dismissed_{banner}": True for banner in BANNERS},
        **{f"guide_v1_{flow}_seen": True for flow in GUIDE_FLOWS},
    }
    # 刚安装、尚未启动过的 App 没有偏好缓存，可以直接写文件。
    target = data / "Library/Preferences" / f"{BUNDLE}.plist"
    target.parent.mkdir(parents=True, exist_ok=True)
    with target.open("wb") as plist:
        plistlib.dump({f"flutter.{key}": value for key, value in prefs.items()}, plist, fmt=plistlib.FMT_BINARY)


class CoverHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


def serve_covers(directory):
    """提供共享合集和播客的封面，端口与 build_fixture_test.dart 一致。"""
    server = http.server.ThreadingHTTPServer(
        ("127.0.0.1", 8910), functools.partial(CoverHandler, directory=directory))
    threading.Thread(target=server.serve_forever, daemon=True).start()


class Maestro:
    """复用一个 maestro mcp 进程，避免每一步都重新启动 JVM。"""

    def __init__(self, udid):
        self.udid = udid
        self.next_id = 0
        self.process = subprocess.Popen(
            [pathlib.Path.home() / ".maestro/bin/maestro", "mcp"], text=True, bufsize=1,
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        self._rpc("initialize", {"protocolVersion": "2024-11-05", "capabilities": {},
                                 "clientInfo": {"name": "store-screenshots", "version": "1"}})
        self._send({"method": "notifications/initialized"})

    def _send(self, message):
        self.process.stdin.write(json.dumps({"jsonrpc": "2.0", **message}) + "\n")

    def _rpc(self, method, params):
        self.next_id += 1
        self._send({"id": self.next_id, "method": method, "params": params})
        for line in self.process.stdout:
            try:
                reply = json.loads(line)
            except json.JSONDecodeError:
                continue
            if reply.get("id") == self.next_id:
                return reply
        raise RuntimeError("maestro mcp 已退出")

    def call(self, tool, **args):
        reply = self._rpc("tools/call", {"name": tool, "arguments": {"device_id": self.udid, **args}})
        text = "".join(c.get("text", "") for c in reply.get("result", {}).get("content", []))
        if reply.get("error") or reply.get("result", {}).get("isError"):
            raise RuntimeError(text or str(reply["error"]))
        return text

    def run(self, commands):
        text = self.call("run", yaml=f"appId: {BUNDLE}\n---\n{commands}")
        if "Failed" in text or '"success":false' in text.replace(" ", ""):
            raise RuntimeError(f"{commands}\n{text[:600]}")

    def inspect(self):
        return self.call("inspect_screen")

    def close(self):
        self.process.terminate()
