#!/usr/bin/env python3
"""Smoke test a release APK only on the disposable CI emulator."""
import json
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from pathlib import Path

serial, apk = sys.argv[1:]
assert os.environ.get('CI') == 'true' and serial.startswith('emulator-'), 'CI emulator required'
app = 'io.github.t3ns4ki.schoolhub'
out = Path('dist/device')
out.mkdir(parents=True, exist_ok=True)


def adb(*args, check=True, timeout=40):
    return subprocess.run(['adb', '-s', serial, *args], check=check,
                          capture_output=True, text=True, timeout=timeout)


def window():
    adb('shell', 'uiautomator', 'dump', '/sdcard/schoolhub-release.xml', check=False)
    result = adb('shell', 'cat', '/sdcard/schoolhub-release.xml', check=False)
    if '<hierarchy' not in result.stdout:
        return []
    (out / 'release-window.xml').write_text(result.stdout)
    return list(ET.fromstring(result.stdout).iter('node'))


def wait_for(texts, scroll=False):
    swipes = 0
    deadline = time.monotonic() + 100
    while time.monotonic() < deadline:
        for node in window():
            text = node.get('text', '') + '\n' + node.get('content-desc', '')
            if 'could not open local data' in text:
                raise AssertionError('Release startup database error')
            if any(value in text for value in texts):
                return node
        if scroll and swipes < 3:
            sizes = re.findall(r'(\d+)x(\d+)', adb('shell', 'wm', 'size').stdout)
            assert sizes, 'Emulator viewport unavailable'
            width, height = map(int, sizes[-1])
            adb('shell', 'input', 'swipe', str(width//2), str(height*8//10),
                str(width//2), str(height*3//10), '400')
            swipes += 1
        time.sleep(2)
    raise AssertionError('Release screen did not show expected content: ' + repr(texts))


try:
    adb('install', '--no-streaming', '-r', apk, timeout=180)
    adb('shell', 'pm', 'clear', app)
    adb('shell', 'am', 'start', '-W', '-n', app + '/' + app + '.MainActivity')
    wait_for(['BilimClass'])
    button = wait_for(['Открыть деморежим', 'Деморежимді ашу', 'Load demo'], scroll=True)
    coordinates = list(map(int, re.findall(r'\d+', button.get('bounds', ''))))
    assert len(coordinates) == 4, button
    x1, y1, x2, y2 = coordinates
    adb('shell', 'input', 'tap', str((x1+x2)//2), str((y1+y2)//2))
    name = json.loads(Path('assets/demo.json').read_text())['profile']['name']
    wait_for([name])
    adb('shell', 'am', 'force-stop', app)
    adb('shell', 'am', 'start', '-W', '-n', app + '/' + app + '.MainActivity')
    wait_for([name])
    adb('shell', 'pidof', app)
    (out / 'release-startup.json').write_text(json.dumps({
        'passed': True, 'build': 'release AOT', 'firstStart': True,
        'demoImport': True, 'persistedAfterRestart': True,
        'signature': 'disposable CI test key',
    }, indent=2) + '\n')
    print('Release AOT first start, demo import and persistence passed')
finally:
    with (out / 'release.png').open('wb') as target:
        subprocess.run(['adb', '-s', serial, 'exec-out', 'screencap', '-p'],
                       stdout=target, timeout=30, check=False)
    (out / 'release-logcat.txt').write_text(adb('logcat', '-d', '-t', '600', check=False).stdout)
