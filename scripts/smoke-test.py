#!/usr/bin/env python3
"""Test the installed Flatpak using temporary demo data, never the user's diary."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time

APP_ID = 'io.github.t3ns4ki.SchoolHub'


def app_process():
    for path in Path('/proc').glob('[0-9]*/cmdline'):
        try:
            argv = path.read_bytes().split(b'\0')
            if argv[0] == b'/app/lib/schoolhub/schoolhub' and b'--self-test' in argv:
                return path.parent
        except (OSError, IndexError):
            pass
    return None


def sample(process):
    status = dict(line.split(':', 1) for line in (process / 'status').read_text().splitlines() if ':' in line)
    # The executable name can contain spaces: parse after the closing parenthesis.
    stat = (process / 'stat').read_text().rsplit(')', 1)[1].split()
    ticks = int(stat[11]) + int(stat[12])
    return {'rss_kib': int(status['VmRSS'].split()[0]), 'peak_kib': int(status['VmHWM'].split()[0]), 'ticks': ticks, 'time': time.monotonic()}


def run(backend, design):
    command = ['flatpak', 'run']
    if backend == 'x11':
        command += ['--nosocket=wayland', '--socket=x11']
    command += [f'--env=GDK_BACKEND={backend}', APP_ID, '--self-test']
    if design == 'transparent':
        command.append('--glass')
    with tempfile.TemporaryDirectory(prefix='schoolhub-smoke-') as directory:
        log = Path(directory) / 'run.log'
        with log.open('w') as output:
            child = subprocess.Popen(command, stdout=output, stderr=subprocess.STDOUT)
            deadline = time.monotonic() + 90
            samples = []
            ready = False
            while child.poll() is None and time.monotonic() < deadline:
                text = log.read_text(errors='replace')
                if 'SCHOOLHUB_SELF_TEST ' in text:
                    ready = True
                    process = app_process()
                    if process:
                        try:
                            samples.append(sample(process))
                        except (OSError, KeyError):
                            pass
                time.sleep(1)
            if child.poll() is None:
                subprocess.run(['flatpak', 'kill', APP_ID], check=False)
                child.wait(timeout=10)
                raise RuntimeError(f'{backend}: timed out\n{log.read_text()}')
        text = log.read_text(errors='replace')
        if child.returncode != 0 or not ready or 'SCHOOLHUB_SELF_TEST_EXIT_OK' not in text:
            raise RuntimeError(f'{backend}: native self-test failed\n{text}')
        diagnostic = json.loads(next(line.removeprefix('SCHOOLHUB_SELF_TEST ') for line in text.splitlines() if line.startswith('SCHOOLHUB_SELF_TEST ')))
        if diagnostic.get('design') != ('liquidGlass' if design == 'transparent' else design):
            raise RuntimeError('Installed application did not use the requested design')
        # Ignore the first 7 seconds of raster initialization and compositor resize settling.
        idle = samples[7:]
        cpu = None
        if len(idle) >= 2:
            cpu = 100 * (idle[-1]['ticks'] - idle[0]['ticks']) / os.sysconf('SC_CLK_TCK') / (idle[-1]['time'] - idle[0]['time'])
        result = {'backend': backend, 'design': design, 'exit_code': child.returncode, 'native_self_test': 'passed', 'rss_mib_max': round(max((s['rss_kib'] for s in samples), default=0) / 1024, 1), 'idle_cpu_percent_one_core': None if cpu is None else round(cpu, 2), 'samples': len(samples), 'background_process_remaining': app_process() is not None}
        print(json.dumps(result), flush=True)
        print(text, flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--backend', choices=['wayland', 'x11', 'both'], default='both')
    parser.add_argument('--design', choices=['materialYou', 'transparent'], default='materialYou')
    args = parser.parse_args()
    for backend in (['wayland', 'x11'] if args.backend == 'both' else [args.backend]):
        run(backend, args.design)
