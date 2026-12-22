#!/bin/sh
set -e
CFG=/Users/runner/moonlight-public/frpc.toml
/usr/bin/python3 - "$CFG" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
s = p.read_text()
parts = s.split('[[proxies]]')
out = [parts[0]]
for part in parts[1:]:
    if 'name = "sunshine-ssh"' in part:
        continue
    if 'name = "sunshine-rtsp-alt"' in part:
        continue
    out.append(part)
s = '[[proxies]]'.join(out).rstrip()
s += '''

[[proxies]]
name = "sunshine-ssh"
type = "tcp"
localIP = "127.0.0.1"
localPort = 2222
remotePort = 22222
'''
p.write_text(s)
PY
/usr/bin/pkill -x frpc 2>/dev/null || true
sleep 2
/usr/bin/python3 - <<'PY'
import os, subprocess
os.chdir('/Users/runner/moonlight-public')
log = open('/tmp/frpc-stdout.log', 'ab')
p = subprocess.Popen(
    ['/Users/runner/moonlight-public/frpc', '-c', '/Users/runner/moonlight-public/frpc.toml'],
    stdin=subprocess.DEVNULL,
    stdout=log,
    stderr=log,
    start_new_session=True,
)
open('/tmp/frpc-new.pid', 'w').write(str(p.pid))
PY
sleep 2
exit 0
