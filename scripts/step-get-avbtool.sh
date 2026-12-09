#!/bin/bash
# Persist avbtool under /opt/tools (WSL wipes /tmp on restart) and verify it.
set -uo pipefail

mkdir -p /opt/tools
cd /opt/tools

if [ ! -d /opt/tools/avb ]; then
	curl -sSL --max-time 180 -o /opt/tools/avb.tar.gz \
		https://codeload.github.com/LineageOS/android_external_avb/tar.gz/refs/heads/lineage-21.0
	tar -xzf /opt/tools/avb.tar.gz -C /opt/tools
	mv /opt/tools/android_external_avb-* /opt/tools/avb
fi

echo "== avb tree"
ls -l /opt/tools/avb | head -12

TOOL=$(find /opt/tools/avb -maxdepth 1 -type f -name 'avbtool*' | head -1)
echo "tool: $TOOL"
python3 "$TOOL" version 2>&1 | head -2 || python3 "$TOOL" --help 2>&1 | head -3
