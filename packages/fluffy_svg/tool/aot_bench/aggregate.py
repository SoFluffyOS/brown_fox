#!/usr/bin/env python3
"""aggregate.py RESULTDIR: medians (and min-max) over the reps of each figure."""
import glob, json, statistics, sys, os

d = sys.argv[1]
runs = {}
for f in sorted(glob.glob(os.path.join(d, '*_[0-9]*.json'))):
    r = json.load(open(f))
    runs.setdefault(r['meta']['renderer'], []).append(r)

def spread(values):
    values = [v for v in values if v == v]
    if not values:
        return None
    return statistics.median(values), min(values), max(values)

def fmt(t, digits=0):
    if t is None:
        return '-'
    m, lo, hi = t
    return f'{m:.{digits}f} ({lo:.{digits}f}-{hi:.{digits}f})'

def get(r, *path):
    for p in path:
        r = r.get(p) if isinstance(r, dict) else None
        if r is None:
            return float('nan')
    return r

names = {'fluffy': 'fluffy_svg', 'flutter_svg': 'flutter_svg', 'jovial': 'jovial_svg'}
print('runs per renderer:', {k: len(v) for k, v in runs.items()})
m = next(iter(runs.values()))[0]['meta']
print('meta:', {k: m[k] for k in ('mode', 'dpr', 'physical_size', 'env')})

for phase in ('warm', 'cold'):
    for metric, label in (('main_thread_cpu_us', 'main thread CPU'), ('parse_us', 'parse'),
                          ('after_parse_us', 'after parse'), ('record_us', 'first record'),
                          ('wall_us', 'wall to picture'), ('raster_toimage_us', 'first raster (toImage)')):
        print(f'\n### {phase}: {label} (us, median over files; median (min-max) over reps)')
        print('| Renderer | icons | badges | illustrations |')
        print('|---|---:|---:|---:|')
        for k, n in names.items():
            if k not in runs:
                continue
            cells = [fmt(spread([get(r, 'costs', phase, s, metric) for r in runs[k]])) for s in ('icons', 'badges', 'illustrations')]
            print(f'| {n} | ' + ' | '.join(cells) + ' |')

print('\n### cold first file')
for k, n in names.items():
    if k in runs:
        print(n, runs[k][0]['costs']['cold_first_file'].get('file'), fmt(spread([get(r, 'costs', 'cold_first_file', 'main_thread_cpu_us') for r in runs[k]])))
        if runs[k][0]['meta'].get('warm_up'):
            print(n, 'warm-up main thread', fmt(spread([get(r, 'meta', 'warm_up', 'main_us') for r in runs[k]])))

print('\n### illustrations per file, main thread us (median over reps)')
files = sorted(next(iter(runs.values()))[0]['costs']['warm_per_file_main_us']['illustrations'])
print('| File | ' + ' | '.join(names[k] for k in names if k in runs) + ' |')
print('|---|' + '---:|' * len(runs))
for f in files:
    cells = []
    for k in names:
        if k in runs:
            cells.append(fmt(spread([r['costs']['warm_per_file_main_us']['illustrations'].get(f, float('nan')) for r in runs[k]])))
    print(f'| {f} | ' + ' | '.join(cells) + ' |')

for scene in ('icons', 'mixed'):
    print(f'\n### frames: {scene} (ms; median (min-max) over reps of each run\'s figure)')
    print('| Renderer | UI median | UI p99 | Raster median | Raster p99 | Total median | Total p99 | frames |')
    print('|---|---:|---:|---:|---:|---:|---:|---:|')
    for k, n in names.items():
        if k not in runs or 'frames' not in runs[k][0]:
            continue
        variants = list(runs[k][0]['frames'][scene].keys())
        for v in variants:
            label = n if v == 'default' else f'{n} {v}'
            cells = [fmt(spread([get(r, 'frames', scene, v, key) for r in runs[k]]), 2)
                     for key in ('ui_median_ms', 'ui_p99_ms', 'raster_median_ms', 'raster_p99_ms', 'total_median_ms', 'total_p99_ms')]
            cells.append(fmt(spread([get(r, 'frames', scene, v, 'frames') for r in runs[k]])))
            print(f'| {label} | ' + ' | '.join(cells) + ' |')
print('\nrss_mb', {n: fmt(spread([r['rss_mb'] for r in runs[k]])) for k, n in names.items() if k in runs})
