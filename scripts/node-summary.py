#!/usr/bin/env python3
"""Print node tree summary (path, compatible, status, reg, interrupts) from a decompiled DTS."""
import re
import sys

path = sys.argv[1]
lines = open(path, encoding='utf-8', errors='replace').read().splitlines()

node_re = re.compile(r'^(\s*)([A-Za-z0-9_,\-\.\+\@]+)\s*\{')
prop_re = re.compile(r'^\s*([A-Za-z0-9_,\-\.\#\?]+)\s*=\s*(.*);')

stack = []
nodes = []


def path_of(pth):
    return '/' + '/'.join(pth)


for ln in lines:
    m = node_re.match(ln)
    if m:
        indent = len(m.group(1))
        name = m.group(2)
        while stack and stack[-1][0] >= indent:
            stack.pop()
        stack.append((indent, name))
        nodes.append({'path': path_of([s[1] for s in stack]), 'props': {}})
        continue
    if ln.strip().startswith('};'):
        if stack:
            stack.pop()
        continue
    pm = prop_re.match(ln)
    if pm and nodes:
        nodes[-1]['props'][pm.group(1)] = pm.group(2).strip()

keys = ('compatible', 'status', 'reg', 'interrupts', 'interrupt-names',
        'qcom,irq-gpio', 'irq-gpio', 'reset-gpio', 'reset-gpios', 'vdd-supply',
        'qcom,bt-reset-gpio', 'qcom,wl-reset-gpio')
for n in nodes:
    p = n['props']
    comp = p.get('compatible', '')
    if not comp:
        continue
    low = comp.lower()
    if not any(k in low for k in ('novatek', 'ktz', 'cs35l', 'ps5169', 'ntag5', 'nanosic',
                                  'goodix', 'hall', 'nvt', 'wsa', 'wcd', 'tp', 'touch',
                                  'sensor', 'eeprom', 'actuator', 'repeater', 'ir-spi',
                                  'hardware-info', 'usb', 'typec', 'pcie', 'wifi', 'cnss')):
        continue
    print(n['path'])
    for k in ('compatible', 'status', 'reg', 'interrupts', 'interrupt-names'):
        if k in p:
            print('    %-18s %s' % (k, p[k]))
