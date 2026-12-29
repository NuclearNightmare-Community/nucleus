"""Release 15 polish story 18: judges the frames of test/tabhover-sweep.ps1.

  uv run --with pillow python test/tabhover-judge.py <run dir> [--baseline <run dir>] [--sheet-tool <contact-sheet.py>]

Each tab is read on a strip at each side of its label, and the darker one counts: the mouse cursor is white and covers at
most one of them, while a plate or flash fills the tab. "rest" is that strip with the pointer away from the tabs, "plate" the
strip with the pointer on the tab. One PASS/FAIL line per state; exit 1 when a line fails.
"""
import argparse
import csv
import os
import statistics
import subprocess
import sys

from PIL import Image

TOL = 8          # grey levels (the investigation's threshold)
MAX_GAP = 70     # ms between captures
LAG = 100        # ms the drawn pointer may trail the real one
PLATE_MAX = 40   # a hover plate this much lighter than rest is a flash, not the theme's dark plate
fails = 0


def line(ok, state, text):
    global fails
    fails += 0 if ok else 1
    print(f"{'PASS' if ok else 'FAIL'} {state}: {text}")


class Frames:
    def __init__(self, folder):
        self.folder = folder
        rows = list(csv.reader(open(os.path.join(folder, 'index.csv'), encoding='utf-8-sig')))
        _, x0, y0, tabs = rows[0]
        self.x0, self.y0 = int(x0), int(y0)
        self.tabs = [tuple(int(v) for v in t.split()) for t in tabs.split('|')]
        self.frames = []
        for i, ms, x, y, phase in rows[1:]:
            self.frames.append(dict(i=int(i), ms=int(ms), x=int(x), y=int(y), phase=phase))
        for f in self.frames:
            im = Image.open(self.path(f)).convert('L')
            f['mean'] = [self._strip(im, t) for t in self.tabs]
            f['under'] = self._underlined(self.path(f))

    def path(self, f):
        return os.path.join(self.folder, f"f{f['i']:03d}.png")

    def _strip(self, im, t):
        means = []
        for x in (t[0] + 6, t[2] - 30):
            box = (x - self.x0, t[1] - self.y0 + 5, x - self.x0 + 24, t[3] - self.y0 - 8)
            data = list(im.crop(box).getdata())
            means.append(sum(data) / len(data))
        return min(means)

    def _underlined(self, path):
        """The tabs whose bottom rows hold the Polar Night accent (a blue-cyan underline)."""
        im = Image.open(path).convert('RGB')
        out = []
        for k, t in enumerate(self.tabs):
            box = (t[0] - self.x0 + 6, t[3] - self.y0 - 4, t[0] - self.x0 + 30, t[3] - self.y0 + 1)
            data = list(im.crop(box).getdata())
            hit = sum(1 for r, g, b in data if b > 150 and b - r > 60)
            if hit >= len(data) * 0.2:
                out.append(k)
        return out

    def settled(self, j, k):
        """True when the pointer was on the same side of tab k in the previous capture and in every capture of the last LAG ms:
        the VM's game draws the pointer (its own cursor is in the picture) up to about that late. A pointer within a pixel
        of the tab's border is on neither side."""
        f, here = self.frames[j], self.side(self.frames[j], k)
        i = j - 1
        while i >= 0 and (i == j - 1 or f['ms'] - self.frames[i]['ms'] <= LAG):
            if self.side(self.frames[i], k) != here:
                return False
            i -= 1
        return here is not None

    def side(self, f, k):
        t = self.tabs[k]
        dx = min(f['x'] - t[0], t[2] - f['x'])
        dy = min(f['y'] - t[1], t[3] - f['y'])
        if min(dx, dy) > 1:
            return True
        return None if min(dx, dy) >= -1 else False

    def inside(self, f, k):
        t = self.tabs[k]
        return t[0] <= f['x'] < t[2] and t[1] <= f['y'] < t[3]

    def phase(self, name):
        return [f for f in self.frames if f['phase'] == name]


def refs(fr):
    rest = [statistics.median(f['mean'][k] for f in fr.phase('rest')[3:]) for k in range(4)]
    plate = [statistics.median(f['mean'][k] for f in fr.phase(f'on{k + 1}')[-8:]) for k in range(4)]
    return rest, plate


def judge_polar(fr):
    rest, plate = refs(fr)
    text = ', '.join(f'tab{k + 1} rest {rest[k]:.0f} plate {plate[k]:.0f}' for k in range(4))
    line(all(TOL < plate[k] - rest[k] <= PLATE_MAX for k in range(4)),
         'polar-night reference', f'the hover plate is visible and dark ({text})')
    gaps = [b['ms'] - a['ms'] for a, b in zip(fr.frames, fr.frames[1:])]
    slow = [g for g in gaps if g > MAX_GAP]
    line(len(slow) <= len(gaps) * 0.01, 'polar-night capture rate',
         f'{len(fr.frames)} frames, median gap {statistics.median(gaps):.0f} ms, max {max(gaps)} ms, {len(slow)} over {MAX_GAP} ms')
    worst = []

    def light(f):
        return [k for k in range(4) if f['mean'][k] > max(plate[k], rest[k]) + TOL]

    # pointer phases: every tab not under the pointer as at rest, the hovered one the plate and no lighter
    for state in ('rest', 'on1', 'on2', 'on3', 'on4', 'off', 'across', 'back', 'inside', 'button'):
        bad, n = [], 0
        for j, f in enumerate(fr.frames):
            if f['phase'] != state or j == 0:
                continue
            for k in range(4):
                here = fr.inside(f, k)
                m = f['mean'][k]
                n += 1
                if k in light(f):
                    bad.append((f, k, m, 'lighter than the hover plate'))
                elif not fr.settled(j, k):
                    continue  # just crossed an edge: render lag
                elif not here and abs(m - rest[k]) > TOL:
                    bad.append((f, k, m, 'not as at rest without the pointer'))
                elif here and abs(m - plate[k]) > TOL:
                    bad.append((f, k, m, 'the hovered tab does not show the plate'))
        worst += bad
        line(not bad, f'polar-night {state}', f'{n} tab readings, {len(bad)} wrong' +
             ''.join(f"; f{f['i']:03d} tab{k + 1} {m:.0f} ({why})" for f, k, m, why in bad[:3]))

    # keyboard phases, pointer off the tabs. The arrows move focus and the game shows the focused tab with them; Q and E
    # change the shown tab and core moves focus to it (story 20), so no tab is focused and unshown: no plate anywhere.
    keys = {'right-2': (1, []), 'right-3': (2, []), 'left-2': (1, []), 'left-1': (0, []),
            'e-2': (1, []), 'e-3': (2, []), 'q-2': (1, []), 'q-1': (0, [])}
    for state, (shown, expect) in keys.items():
        frames = fr.phase(state)
        bad = []
        for f in frames:
            plated = [k for k in range(4) if abs(f['mean'][k] - rest[k]) > TOL]
            for k in light(f):
                bad.append((f, k, f['mean'][k], 'lighter than the hover plate'))
            for k in plated:
                if k in f['under']:
                    bad.append((f, k, f['mean'][k], 'the shown tab has a plate'))
                elif abs(f['mean'][k] - plate[k]) > TOL:
                    bad.append((f, k, f['mean'][k], 'neither rest nor the plate'))
            # once the key press has drawn, every frame has exactly the expected plate (a missing or blinking one fails)
            if f['ms'] - frames[0]['ms'] > LAG and plated != expect:
                k = (expect or plated)[0]
                bad.append((f, k, f['mean'][k], f'plate on {[n + 1 for n in plated]}, want {[n + 1 for n in expect]}'))
            if len(plated) > 1:
                bad.append((f, plated[1], f['mean'][plated[1]], f'{len(plated)} tabs with a plate'))
        end = frames[-1]
        plated = [k for k in range(4) if abs(end['mean'][k] - rest[k]) > TOL]
        under = end['under']
        if plated != expect or under != [shown]:
            k = (expect or [shown])[0]
            bad.append((end, k, end['mean'][k], f'settled: plate on {[n + 1 for n in plated]}, want {[n + 1 for n in expect]}; '
                        f'underline {[n + 1 for n in under]}, want {[shown + 1]}'))
        worst += bad
        line(not bad, f'polar-night {state}', f"{len(frames)} frames, settled plate on {[k + 1 for k in plated]}, underline {[k + 1 for k in under]}, {len(bad)} wrong" +
             ''.join(f"; f{f['i']:03d} tab{k + 1} {m:.0f} ({why})" for f, k, m, why in bad[:3]))
    return worst


def judge_nightmare(fr, before):
    states = ['rest', 'on1', 'on2', 'on3', 'on4', 'off']

    def med(frames_of, state):
        got = frames_of.phase(state)[-8:]
        return [statistics.median(f['mean'][k] for f in got) for k in range(4)]

    for state in states:
        now = med(fr, state)
        if before:
            was = med(before, state)
            line(all(abs(a - b) <= TOL for a, b in zip(now, was)), f'nightmare {state}',
                 'as the unchanged build: ' + ' '.join(f'{a:.0f}/{b:.0f}' for a, b in zip(now, was)))
        else:
            print(f"SKIP nightmare {state}: no --baseline to compare with: " + ' '.join(f'{a:.0f}' for a in now))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('run')
    ap.add_argument('--baseline')
    ap.add_argument('--sheet-tool')
    a = ap.parse_args()
    polar = Frames(os.path.join(a.run, 'polar-night'))
    night = Frames(os.path.join(a.run, 'nightmare'))
    before = Frames(os.path.join(a.baseline, 'nightmare')) if a.baseline else None
    worst = judge_polar(polar)
    judge_nightmare(night, before)

    if a.sheet_tool:
        shots = [(polar.path(polar.phase('rest')[-1]), 'polar-night rest')]
        shots += [(polar.path(polar.phase(f'on{k}')[-1]), f'polar-night pointer on tab {k}') for k in range(1, 5)]
        shots += [(polar.path(polar.phase(s)[-1]), f'polar-night key {s}') for s in ('right-2', 'left-1', 'e-2', 'e-3')]
        seen = set()
        for f, k, m, why in worst:
            if f['i'] in seen or len(seen) >= 8:
                continue
            seen.add(f['i'])
            shots.append((polar.path(f), f"WRONG f{f['i']:03d} {f['phase']} tab{k + 1}: {why}"))
        shots += [(night.path(night.phase(s)[-1]), f'nightmare {s}') for s in ('rest', 'on2')]
        if before:
            shots += [(before.path(before.phase(s)[-1]), f'nightmare {s} (unchanged build)') for s in ('rest', 'on2')]
        sheet = os.path.join(a.run, 'sheet.png')
        subprocess.run([sys.executable, a.sheet_tool, '--out', sheet, '--cols', '1', '--width', '830', '--crop', 'none']
                       + [f'{p}={c}' for p, c in shots], check=True)
        print(f'sheet: {sheet}')
    print(f'{fails} failed')
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())
