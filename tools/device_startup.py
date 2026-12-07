#!/usr/bin/env python3
"""Measure Android Activity launch/resume times for Todo Test only.

Close any unsaved editor first. Cold samples stop only Todo Test's process;
no data is cleared. Output contains numeric timings, never screen contents.
The first line records battery temperature and thermal status: compare runs
only when they match.
"""
import argparse
import json
import re
import subprocess
import time

PACKAGE = 'app.deterministic.todo.deterministic_todo.dev'


def device_conditions(battery, thermal, window):
    """What makes two runs comparable: a hot, throttled phone launches
    about 1.4 times slower (6 December 2026), and nothing launches behind
    the lock screen."""
    def number(pattern, text):
        match = re.search(pattern, text, re.M)
        return int(match.group(1)) if match else None

    tenths = number(r'^\s*temperature:\s*(\d+)\s*$', battery)
    status = number(r'Thermal Status:\s*(\d+)', thermal)
    return {
        'battery_celsius': None if tenths is None else tenths / 10,
        'thermal_status': status,
        'throttled': status is not None and status >= 2,
        'locked': 'mDreamingLockscreen=true' in window,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--serial', required=True)
    args = parser.parse_args()

    def adb(*parts):
        return subprocess.check_output(
            ['adb', '-s', args.serial, *parts], text=True, timeout=40,
        )

    if adb('get-state').strip() != 'device':
        raise SystemExit('Authorized device required')
    conditions = device_conditions(
        adb('shell', 'dumpsys', 'battery'),
        adb('shell', 'dumpsys', 'thermalservice'),
        adb('shell', 'dumpsys', 'window'),
    )
    print(json.dumps({'phase': 'device_conditions', **conditions}), flush=True)
    if conditions['locked']:
        raise SystemExit('Unlock the phone first: launches behind the lock screen are not measured')
    for mode in ['cold_process', 'warm_resume']:
        for sample in range(3):
            if mode == 'cold_process':
                adb('shell', 'am', 'force-stop', PACKAGE)
            else:
                adb('shell', 'input', 'keyevent', 'KEYCODE_HOME')
            time.sleep(1)
            output = adb('shell', 'am', 'start', '-W', '-n',
                         PACKAGE + '/app.deterministic.todo.deterministic_todo.MainActivity')
            result = {'phase': 'operational_android_launch', 'mode': mode, 'sample': sample}
            for line in output.splitlines():
                if line.startswith(('TotalTime:', 'WaitTime:', 'ThisTime:')):
                    name, value = line.split(':', 1)
                    result[name] = int(value)
            print(json.dumps(result), flush=True)
            time.sleep(3)


if __name__ == '__main__':
    main()
