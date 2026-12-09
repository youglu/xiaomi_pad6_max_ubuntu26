#!/usr/bin/env python3
"""Summarize mdss-dsi panel nodes (name/resolution/timing) from a decompiled yudi DTS."""
import re
import sys

path = sys.argv[1]
lines = open(path, encoding='utf-8', errors='replace').read().splitlines()

node_re = re.compile(r'^(\s*)([A-Za-z0-9_,\-@\.]+)\s*\{')
prop_re = re.compile(r'^\s*([A-Za-z0-9_,\-\.\#]+)\s*=\s*(.*);')

cur = None
depth = 0
stack = []
panels = []
for ln in lines:
    m = node_re.match(ln)
    if m:
        stack.append((len(m.group(1)), m.group(2)))
        if 'mdss_dsi' in m.group(2):
            cur = {'node': m.group(2), 'props': {}, 'depth': len(m.group(1))}
            panels.append(cur)
        continue
    if ln.strip().startswith('};'):
        if stack:
            sz, nm = stack.pop()
            if cur and cur['node'] == nm:
                cur = None
        continue
    if cur is not None:
        pm = prop_re.match(ln)
        if pm:
            cur['props'][pm.group(1)] = pm.group(2).strip()

for p in panels:
    pr = p['props']
    name = pr.get('qcom,mdss-dsi-panel-name', '?')
    w = pr.get('qcom,mdss-dsi-panel-width', '?')
    h = pr.get('qcom,mdss-dsi-panel-height', '?')
    fps = pr.get('qcom,mdss-dsi-panel-framerate', '?')
    clock = pr.get('qcom,mdss-dsi-panel-clockrate', '?')
    if w == '?' and h == '?':
        continue
    print('%-46s %sx%s @%s clk=%s' % (p['node'], w, h, fps, clock))
    print('    name: %s' % name)
