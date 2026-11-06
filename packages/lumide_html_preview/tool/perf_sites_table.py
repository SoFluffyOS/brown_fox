"""Tables of tool/perf_sites.sh output.

  python3 -I tool/perf_sites_table.py RUN.log            one run
  python3 -I tool/perf_sites_table.py BEFORE.log AFTER.log   before -> after
"""
import statistics
import sys

COLUMNS = ['cold', 'warm', 'editReload', 'relayout', 'fullLayout', 'scrollAvg',
           'scrollWorst', 'withPageMB', 'rssMB']


def read(path):
    pages = {}
    with open(path) as handle:
        for line in handle:
            parts = line.split()
            if len(parts) < 3 or parts[0] != 'PERF' or '=' not in parts[2]:
                continue
            values = {}
            for part in parts[2:]:
                key, _, value = part.partition('=')
                try:
                    values[key] = float(value)
                except ValueError:
                    pass
            pages[parts[1]] = values
    return pages


def cell(before, after, key):
    if before is None:
        return f'{after.get(key, 0):.2f}'
    old, new = before.get(key, 0), after.get(key, 0)
    return f'{old:.2f}->{new:.2f}'


def main(paths):
    runs = [read(path) for path in paths]
    after = runs[-1]
    before = runs[0] if len(runs) > 1 else None
    print('| page | ' + ' | '.join(COLUMNS) + ' |')
    print('|' + '---|' * (len(COLUMNS) + 1))
    for name in sorted(after):
        old = before.get(name) if before else None
        if before is not None and old is None:
            continue
        print(f'| {name} | ' +
              ' | '.join(cell(old, after[name], key) for key in COLUMNS) +
              ' |')
    names = [name for name in after if before is None or name in before]
    for label, pick in (('sum', sum), ('median', statistics.median)):
        row = []
        for key in COLUMNS:
            new = pick([after[name].get(key, 0) for name in names])
            if before is None:
                row.append(f'{new:.2f}')
                continue
            old = pick([before[name].get(key, 0) for name in names])
            change = (new - old) / old * 100 if old else 0
            row.append(f'{old:.2f}->{new:.2f} ({change:+.0f}%)')
        print(f'| {label} | ' + ' | '.join(row) + ' |')


main(sys.argv[1:])
