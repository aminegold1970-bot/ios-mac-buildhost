#!/bin/sh
# validate_ipa.sh - validate a packaged DrunkenGoddess IPA (read-only).
# Usage: sh validate_ipa.sh [/path/to/ipa]
# Default IPA: /var/jb/tmp/dg/DrunkenGoddess.ipa

IPA="${1:-/var/jb/tmp/dg/DrunkenGoddess.ipa}"
EXPECTED_BUNDLE_ID="com.pukey.drunkengoddessreflux"

PASS=0
FAIL=0
WARN=0
WORKDIR=""

cleanup() {
    if [ -n "$WORKDIR" ] && [ -d "$WORKDIR" ]; then
        rm -rf "$WORKDIR"
    fi
}
trap cleanup EXIT HUP INT TERM

say_pass() { PASS=$((PASS + 1)); printf 'PASS: %s\n' "$*"; }
say_fail() { FAIL=$((FAIL + 1)); printf 'FAIL: %s\n' "$*"; }
say_warn() { WARN=$((WARN + 1)); printf 'WARN: %s\n' "$*"; }
say_skip() { printf 'SKIP: %s\n' "$*"; }

print_summary() {
    printf '\n----- SUMMARY -----\n'
    printf 'checks: %d passed, %d failed, %d warnings\n' "$PASS" "$FAIL" "$WARN"
    if [ "$FAIL" -eq 0 ]; then
        printf 'RESULT: PASS\n'
    else
        printf 'RESULT: FAIL\n'
    fi
}

process_results() {
    _res_file="$1"
    [ -f "$_res_file" ] || return 0
    while IFS= read -r _line || [ -n "$_line" ]; do
        case "$_line" in
            PASS\|*) say_pass "${_line#PASS|}" ;;
            FAIL\|*) say_fail "${_line#FAIL|}" ;;
            WARN\|*) say_warn "${_line#WARN|}" ;;
            SKIP\|*) say_skip "${_line#SKIP|}" ;;
            *) printf '%s\n' "$_line" ;;
        esac
    done < "$_res_file"
}

report_crash() {
    _rc="$1"
    _err="$2"
    _label="$3"
    if [ "$_rc" -ne 0 ]; then
        _first=""
        if [ -f "$_err" ]; then
            IFS= read -r _first < "$_err" || true
        fi
        say_fail "$_label crashed (rc=$_rc): ${_first:-unknown error}"
    fi
}

printf 'DrunkenGoddess IPA validation\n'
printf 'IPA: %s\n' "$IPA"

# Locate this script's directory for native/Info.plist.
SCRIPT_DIR=$(dirname "$0")
if [ -d "$SCRIPT_DIR" ]; then
    SCRIPT_DIR=$(cd "$SCRIPT_DIR" 2>/dev/null && pwd) || true
fi
REF_PLIST=""
if [ -n "${DG_NATIVE_INFO_PLIST:-}" ] && [ -f "$DG_NATIVE_INFO_PLIST" ]; then
    REF_PLIST="$DG_NATIVE_INFO_PLIST"
fi
if [ -z "$REF_PLIST" ]; then
    for _cand in "$SCRIPT_DIR/native/Info.plist" "/var/jb/tmp/goddess/native/Info.plist" "$SCRIPT_DIR/Info.plist"; do
        if [ -f "$_cand" ]; then
            REF_PLIST="$_cand"
            break
        fi
    done
fi

# ---------------------------------------------------------------------------
# 1. File exists / nonempty / size / sha256
# ---------------------------------------------------------------------------
if [ ! -f "$IPA" ]; then
    say_fail "file: not found or not a regular file: $IPA"
    print_summary
    exit 1
fi
if [ ! -s "$IPA" ]; then
    say_fail "file: empty file: $IPA"
    print_summary
    exit 1
fi

# Find python3 (needed for zip/plist/Mach-O/JSON checks).
PY=""
for _cand in python3 /var/jb/usr/bin/python3 /usr/bin/python3; do
    if command -v "$_cand" >/dev/null 2>&1; then
        PY="$_cand"
        break
    fi
done
if [ -z "$PY" ]; then
    say_fail "python3: not found (required for plist/zip/Mach-O checks)"
    print_summary
    exit 1
fi

SIZE=$(wc -c < "$IPA" | tr -d ' ')
compute_sha256() {
    _f="$1"
    if command -v shasum >/dev/null 2>&1; then
        _h=$(shasum -a 256 "$_f") || return 1
        printf '%s\n' "${_h%% *}"
    elif command -v openssl >/dev/null 2>&1; then
        _h=$(openssl dgst -sha256 "$_f") || return 1
        printf '%s\n' "${_h##* }"
    elif command -v sha256sum >/dev/null 2>&1; then
        _h=$(sha256sum "$_f") || return 1
        printf '%s\n' "${_h%% *}"
    else
        "$PY" - "$_f" <<'PYHASH'
import hashlib, sys
h = hashlib.sha256()
with open(sys.argv[1], 'rb') as f:
    for chunk in iter(lambda: f.read(1048576), b''):
        h.update(chunk)
print(h.hexdigest())
PYHASH
    fi
}
HASH=$(compute_sha256 "$IPA")
if [ -z "$HASH" ]; then
    say_fail "file: unable to compute sha256"
else
    say_pass "file: exists and nonempty, size=$SIZE bytes, sha256=$HASH"
fi

WORKDIR=$(mktemp -d "${TMPDIR:-/tmp}/dg_validate.XXXXXX") || {
    say_fail "temp: unable to create temp directory with mktemp"
    print_summary
    exit 1
}

# Check that the IPA is a valid, readable ZIP archive.
if "$PY" - "$IPA" > "$WORKDIR/zip.out" 2> "$WORKDIR/zip.err" <<'PYZIP'
import sys, zipfile
try:
    with zipfile.ZipFile(sys.argv[1], 'r') as z:
        names = z.namelist()
        if not names:
            raise ValueError('archive has no entries')
except Exception as e:
    sys.stderr.write('zip error: %s\n' % e)
    sys.exit(1)
sys.exit(0)
PYZIP
then
    say_pass "zip: valid, readable ZIP archive"
else
    _first=""
    if [ -f "$WORKDIR/zip.err" ]; then
        IFS= read -r _first < "$WORKDIR/zip.err" || true
    fi
    say_fail "zip: not a valid/readable ZIP archive${_first:+ ($_first)}"
    print_summary
    exit 1
fi

# ---------------------------------------------------------------------------
# 2. Zip structure + manifest + extract Info.plist to temp
# ---------------------------------------------------------------------------
"$PY" - "$IPA" "$WORKDIR" > "$WORKDIR/inventory.out" 2> "$WORKDIR/inventory.err" <<'PYINV'
import os, re, sys, zipfile

ipa, work = sys.argv[1], sys.argv[2]
try:
    z = zipfile.ZipFile(ipa, 'r')
    names = z.namelist()
except Exception as e:
    sys.stderr.write('cannot open zip: %s\n' % e)
    sys.exit(2)

apps = set()
for n in names:
    m = re.match(r'^Payload/([^/]+\.app)(?:/|$)', n)
    if m:
        apps.add('Payload/' + m.group(1))
apps = sorted(apps)
if len(apps) != 1:
    if apps:
        sys.stderr.write('expected exactly one Payload/*.app/, found: %s\n' % ', '.join(apps))
    else:
        sys.stderr.write('no Payload/*.app/ bundle found in IPA\n')
    sys.exit(3)

app = apps[0].rstrip('/') + '/'
assert app.startswith('Payload/') and app.endswith('.app/')

# Top-level Payload entries (directories and files).
payload_children = {}
for n in names:
    if not n.startswith('Payload/'):
        continue
    rest = n[len('Payload/'):]
    if not rest:
        continue
    if '/' in rest:
        first = rest.split('/', 1)[0]
        key = first + '/'
    else:
        key = rest
    ent = payload_children.setdefault(key, [0, 0])
    if not n.endswith('/'):
        info = z.getinfo(n)
        ent[0] += 1
        ent[1] += info.file_size

# Top-level entries inside the .app bundle.
app_children = {}
for n in names:
    if not n.startswith(app):
        continue
    rest = n[len(app):]
    if not rest:
        continue
    if '/' in rest:
        first = rest.split('/', 1)[0]
        key = first + '/'
    else:
        key = rest
    ent = app_children.setdefault(key, [0, 0])
    if not n.endswith('/'):
        info = z.getinfo(n)
        ent[0] += 1
        ent[1] += info.file_size

print('Manifest:')
print('  Payload top-level:')
for k in sorted(payload_children):
    c, b = payload_children[k]
    if k.endswith('/'):
        print('    %s (%d file%s, %d bytes)' % (k, c, '' if c == 1 else 's', b))
    else:
        print('    %s (%d bytes)' % (k, b))
print('  App top-level (%s):' % app)
for k in sorted(app_children):
    c, b = app_children[k]
    if k.endswith('/'):
        print('    %s (%d file%s, %d bytes)' % (k, c, '' if c == 1 else 's', b))
    else:
        print('    %s (%d bytes)' % (k, b))

# Extract Info.plist into temp dir for plistlib parsing.
plist_entry = app + 'Info.plist'
if plist_entry in names:
    data = z.read(plist_entry)
    with open(os.path.join(work, 'Info.plist'), 'wb') as f:
        f.write(data)

with open(os.path.join(work, 'approot'), 'w') as f:
    f.write(app.rstrip('/'))
sys.exit(0)
PYINV
INV_RC=$?
if [ "$INV_RC" -eq 0 ]; then
    APP_ROOT=$(cat "$WORKDIR/approot" 2>/dev/null)
    say_pass "structure: single app bundle found: ${APP_ROOT}/"
    cat "$WORKDIR/inventory.out"
else
    _first=""
    if [ -f "$WORKDIR/inventory.err" ]; then
        IFS= read -r _first < "$WORKDIR/inventory.err" || true
    fi
    say_fail "structure: ${_first:-no single Payload/*.app/ bundle found}"
    print_summary
    exit 1
fi

# ---------------------------------------------------------------------------
# 3. Info.plist checks (python3 plistlib from extracted temp file)
# ---------------------------------------------------------------------------
"$PY" - "$WORKDIR" "$REF_PLIST" "$EXPECTED_BUNDLE_ID" > "$WORKDIR/plist.res" 2> "$WORKDIR/plist.err" <<'PYPLIST'
import os, plistlib, sys

work, refpath, expected_id = sys.argv[1], sys.argv[2], sys.argv[3]

def out(tag, msg):
    print(tag + '|' + msg)

plist_path = os.path.join(work, 'Info.plist')
pl = None
try:
    with open(plist_path, 'rb') as f:
        pl = plistlib.load(f)
    out('PASS', 'plist.parse: Info.plist parsed with plistlib from extracted temp file')
except Exception as e:
    out('FAIL', 'plist.parse: Info.plist missing or unparseable: %s' % e)

exe = 'DrunkenGoddess'
if pl is not None:
    bid = pl.get('CFBundleIdentifier')
    if bid == expected_id:
        out('PASS', 'plist.bundle_id: %s' % bid)
    else:
        out('FAIL', 'plist.bundle_id: expected %s, got %r' % (expected_id, bid))

    e = pl.get('CFBundleExecutable')
    if isinstance(e, str) and e:
        exe = e
        out('PASS', 'plist.executable: CFBundleExecutable=%s' % exe)
    else:
        out('FAIL', 'plist.executable: CFBundleExecutable missing/invalid')
else:
    out('FAIL', 'plist.bundle_id: cannot check (Info.plist not parsed)')
    out('FAIL', 'plist.executable: cannot check (Info.plist not parsed)')

with open(os.path.join(work, 'exe_name'), 'w') as f:
    f.write(exe)

ref = None
if refpath and os.path.isfile(refpath):
    try:
        with open(refpath, 'rb') as f:
            ref = plistlib.load(f)
        out('PASS', 'plist.ref: loaded native reference %s' % refpath)
    except Exception as e:
        out('FAIL', 'plist.ref: cannot parse native reference %s: %s' % (refpath, e))
else:
    out('FAIL', 'plist.ref: native Info.plist not found (set DG_NATIVE_INFO_PLIST)')

if pl is not None and ref is not None:
    for key in ('CFBundleShortVersionString', 'CFBundleVersion'):
        av = pl.get(key)
        ev = ref.get(key)
        if ev is None:
            out('FAIL', 'plist.%s: reference native/Info.plist missing key' % key)
        elif av == ev:
            out('PASS', 'plist.%s: %s (matches native/Info.plist)' % (key, av))
        else:
            out('FAIL', 'plist.%s: ipa=%s != native=%s' % (key, av, ev))
elif ref is not None:
    out('FAIL', 'plist.version: cannot compare versions (Info.plist not parsed)')
elif pl is not None:
    out('FAIL', 'plist.version: cannot compare versions (native reference unavailable)')
sys.exit(0)
PYPLIST
PLIST_RC=$?
process_results "$WORKDIR/plist.res"
report_crash "$PLIST_RC" "$WORKDIR/plist.err" "plist check"

EXE_NAME=$(cat "$WORKDIR/exe_name" 2>/dev/null)
[ -n "$EXE_NAME" ] || EXE_NAME="DrunkenGoddess"

# ---------------------------------------------------------------------------
# 4. Executable exists / extracted / Mach-O arm64 / optional codesign
# ---------------------------------------------------------------------------
"$PY" - "$IPA" "$WORKDIR" "$APP_ROOT" "$EXE_NAME" > "$WORKDIR/exe.res" 2> "$WORKDIR/exe.err" <<'PYEXE'
import os, sys, zipfile

ipa, work, approot, exe_name = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]

def out(tag, msg):
    print(tag + '|' + msg)

z = zipfile.ZipFile(ipa, 'r')
names = set(z.namelist())
app = approot.rstrip('/') + '/'
entry = app + exe_name
if entry not in names:
    out('FAIL', 'executable.exists: missing %s in IPA' % entry)
    sys.exit(0)
if entry.endswith('/'):
    out('FAIL', 'executable.exists: %s is a directory, not a file' % entry)
    sys.exit(0)
try:
    data = z.read(entry)
except Exception as e:
    out('FAIL', 'executable.exists: cannot read %s: %s' % (entry, e))
    sys.exit(0)
if not data:
    out('FAIL', 'executable.exists: %s is empty' % entry)
    sys.exit(0)
with open(os.path.join(work, 'exe'), 'wb') as f:
    f.write(data)
out('PASS', 'executable.exists: %s (%d bytes)' % (entry, len(data)))
sys.exit(0)
PYEXE
EXE_RC=$?
process_results "$WORKDIR/exe.res"
report_crash "$EXE_RC" "$WORKDIR/exe.err" "executable check"

if [ -f "$WORKDIR/exe" ]; then
    "$PY" - "$WORKDIR" > "$WORKDIR/macho.res" 2> "$WORKDIR/macho.err" <<'PYMACHO'
import os, struct, sys

work = sys.argv[1]
path = os.path.join(work, 'exe')
size = os.path.getsize(path)

def out(tag, msg):
    print(tag + '|' + msg)

ARM64 = 0x0100000C
MH_MAGIC_64 = 0xFEEDFACF
FAT_MAGIC = 0xCAFEBABE
FAT_MAGIC_64 = 0xCAFEBABF

with open(path, 'rb') as f:
    head = f.read(4096)
if len(head) < 28:
    out('FAIL', 'executable.macho: too small (%d bytes)' % size)
    sys.exit(0)

be_magic = struct.unpack('>I', head[:4])[0]
if be_magic in (FAT_MAGIC, FAT_MAGIC_64):
    nfat = struct.unpack('>I', head[4:8])[0]
    ent_size = 20 if be_magic == FAT_MAGIC else 32
    found = []
    for i in range(min(nfat, 64)):
        off = 8 + i * ent_size
        if off + 4 > len(head):
            break
        ct = struct.unpack('>I', head[off:off + 4])[0]
        found.append(ct)
        if ct == ARM64:
            out('PASS', 'executable.macho: fat Mach-O containing arm64 slice (size=%d bytes)' % size)
            sys.exit(0)
    out('FAIL', 'executable.macho: fat Mach-O without arm64 slice (cputypes=%s)' %
        ', '.join('0x%08x' % c for c in found))
    sys.exit(0)

if head[:4] == b'\xcf\xfa\xed\xfe':
    ct = struct.unpack('<I', head[4:8])[0]
    st = struct.unpack('<I', head[8:12])[0]
    bits = 64
    magic_txt = '0xfeedfacf (LE)'
elif head[:4] == b'\xfe\xed\xfa\xcf':
    ct = struct.unpack('>I', head[4:8])[0]
    st = struct.unpack('>I', head[8:12])[0]
    bits = 64
    magic_txt = '0xfeedfacf (BE)'
elif head[:4] in (b'\xce\xfa\xed\xfe', b'\xfe\xed\xfa\xce'):
    ct = struct.unpack('<I' if head[:4] == b'\xce\xfa\xed\xfe' else '>I', head[4:8])[0]
    out('FAIL', 'executable.macho: Mach-O is 32-bit, expected 64-bit arm64 (cputype=0x%08x)' % ct)
    sys.exit(0)
else:
    out('FAIL', 'executable.macho: not a Mach-O file (magic=%s, first4=%s)' %
        ('0x%08x' % be_magic, head[:4].hex()))
    sys.exit(0)

if bits == 64 and ct == ARM64:
    out('PASS', 'executable.macho: Mach-O 64-bit arm64 (magic=%s, cputype=0x%08x, cpusubtype=0x%08x, size=%d bytes)' %
        (magic_txt, ct, st, size))
else:
    out('FAIL', 'executable.macho: expected Mach-O 64-bit arm64 (cputype=0x0100000c), got bits=%d cputype=0x%08x' %
        (bits, ct))
sys.exit(0)
PYMACHO
    MACHO_RC=$?
    process_results "$WORKDIR/macho.res"
    report_crash "$MACHO_RC" "$WORKDIR/macho.err" "Mach-O check"

    # Optional codesign check (only if codesign exists; warn, do not fail).
    if command -v codesign >/dev/null 2>&1; then
        CS_OUT=$(codesign -dv "$WORKDIR/exe" 2>&1)
        CS_RC=$?
        case "$CS_OUT" in
            *"Signature=adhoc"*)
                say_pass "codesign: ad-hoc signature present on executable (Signature=adhoc)"
                ;;
            *"Authority="*)
                if codesign --verify "$WORKDIR/exe" >/dev/null 2>&1; then
                    say_pass "codesign: signed (Authority present) and standalone executable verifies"
                else
                    say_warn "codesign: Authority present but standalone executable verification failed (warning only)"
                fi
                ;;
            *)
                if [ "$CS_RC" -ne 0 ]; then
                    say_warn "codesign: executable not signed or signature unreadable (optional warning)"
                else
                    say_warn "codesign: codesign metadata present but ad-hoc/valid signature not detected (optional warning)"
                fi
                ;;
        esac
    else
        say_skip "codesign: command not available; signature check skipped (optional)"
    fi
fi

# ---------------------------------------------------------------------------
# 5. Resource checks (accepts app root layout or app/Resources/ prefix)
# ---------------------------------------------------------------------------
"$PY" - "$IPA" "$APP_ROOT" > "$WORKDIR/res.res" 2> "$WORKDIR/res.err" <<'PYRES'
import json, sys, zipfile

ipa, approot = sys.argv[1], sys.argv[2]

def out(tag, msg):
    print(tag + '|' + msg)

try:
    z = zipfile.ZipFile(ipa, 'r')
    infos = {}
    for i in z.infolist():
        if i.is_dir():
            continue
        infos[i.filename] = i
except Exception as e:
    out('FAIL', 'resources: cannot read IPA zip: %s' % e)
    sys.exit(0)

names = list(infos.keys())
app = approot.rstrip('/') + '/'

has_res_dir = any(
    n.startswith(app + 'Resources/wb/') or
    n.startswith(app + 'Resources/text/') or
    n.startswith(app + 'Resources/data/')
    for n in names
)
if has_res_dir:
    res = app + 'Resources/'
    layout = 'app/Resources/'
    prefix_note = 'Resources/'
else:
    res = app
    layout = 'app root (Resources/. copied into .app by build.sh)'
    prefix_note = '<app>/'
out('PASS', 'resources.layout: %s [checking %s]' % (layout, prefix_note))

# Key files: presence, non-empty, valid JSON.
keys = [
    'wb/WB_GameMenu.json',
    'wb/WB_TrickList.json',
    'wb/WB_Setting.json',
    'text/UI.json',
    'text/System.json',
]
parsed = {}
for k in keys:
    path = res + k
    if path not in infos:
        out('FAIL', 'resource.key: missing %s%s' % (res[len(app):], k))
        continue
    size = infos[path].file_size
    if size == 0:
        out('FAIL', 'resource.key: empty %s%s' % (res[len(app):], k))
        continue
    try:
        raw = z.read(path)
        parsed[k] = json.loads(raw)
        out('PASS', 'resource.key: %s%s (%d bytes, valid JSON)' % (res[len(app):], k, size))
    except Exception as e:
        out('FAIL', 'resource.key: %s%s invalid JSON: %s' % (res[len(app):], k, e))

def collect_strings(obj, acc):
    if isinstance(obj, str):
        acc.add(obj)
    elif isinstance(obj, dict):
        for kk, vv in obj.items():
            acc.add(kk)
            collect_strings(vv, acc)
    elif isinstance(obj, list):
        for vv in obj:
            collect_strings(vv, acc)

node_map = [
    ('wb/WB_GameMenu.json', ['TrickListButton', 'SoulPanel', 'SoulPopup']),
    ('wb/WB_TrickList.json', ['CardArea', 'RankPopupOnRight']),
]
for k, nodes in node_map:
    if k not in parsed:
        out('FAIL', 'resource.nodes: cannot check %s (missing or not valid JSON)' % k)
        continue
    acc = set()
    collect_strings(parsed[k], acc)
    missing = [n for n in nodes if n not in acc]
    if missing:
        out('FAIL', 'resource.nodes: %s missing expected nodes: %s' % (k, ', '.join(missing)))
    else:
        out('PASS', 'resource.nodes: %s contains %s' % (k, ', '.join(nodes)))

def stats(rel):
    pref = res + rel
    files = [n for n in names if n.startswith(pref)]
    return len(files), sum(infos[n].file_size for n in files)

def count_prefix(rel):
    pref = res + rel
    return sum(1 for n in names if n.startswith(pref))

# data/ presence + game data.
data_cnt, data_sz = stats('data/')
data_event = count_prefix('data/Game/EventScript/')
data_play = count_prefix('data/Game/Gameplay/')
if data_cnt > 0 and (data_event + data_play) > 0:
    out('PASS', 'resources.data: %sdata/ has %d files (%d bytes); game data: EventScript=%d, Gameplay=%d files' %
        (res[len(app):], data_cnt, data_sz, data_event, data_play))
else:
    out('FAIL', 'resources.data: data/ missing/empty or data/Game/EventScript+Gameplay missing (data files=%d, EventScript=%d, Gameplay=%d)' %
        (data_cnt, data_event, data_play))

# fonts/ presence + count.
font_cnt, font_sz = stats('fonts/')
font_files = [n for n in names if n.startswith(res + 'fonts/') and n.lower().endswith(('.ttf', '.otf', '.ttc'))]
if font_cnt > 0 and len(font_files) > 0:
    out('PASS', 'resources.fonts: %sfonts/ has %d files (%d bytes), %d font files' %
        (res[len(app):], font_cnt, font_sz, len(font_files)))
else:
    out('FAIL', 'resources.fonts: fonts/ missing or has no font files (files=%d, fonts=%d)' %
        (font_cnt, len(font_files)))

# bar/ presence + bar data.
bar_cnt, bar_sz = stats('bar/')
bar_keys = [
    'bar/bar_assets.json',
    'bar/bar_layout.json',
    'bar/bar_meta.json',
    'bar/bar_orig_mats.json',
    'bar/bar_walk.json',
]
missing_bar = [k for k in bar_keys if (res + k) not in infos]
bar_game_cnt = count_prefix('bar/pack/Game/')
bar_movies_cnt = count_prefix('bar/movies/')
if bar_cnt > 0 and not missing_bar and bar_game_cnt > 0:
    out('PASS', 'resources.bar: %sbar/ has %d files (%d bytes); bar JSONs present; pack/Game=%d, movies=%d files' %
        (res[len(app):], bar_cnt, bar_sz, bar_game_cnt, bar_movies_cnt))
else:
    reasons = []
    if bar_cnt == 0:
        reasons.append('bar/ empty/missing')
    if missing_bar:
        reasons.append('missing ' + ', '.join(missing_bar))
    if bar_game_cnt == 0:
        reasons.append('bar/pack/Game empty/missing')
    out('FAIL', 'resources.bar: ' + '; '.join(reasons))

# Counts across resource dirs.
count_parts = []
core_ok = True
for d in ('wb/', 'text/', 'data/', 'fonts/', 'bar/', 'img/', 'frames/'):
    c, s = stats(d)
    count_parts.append('%s=%d' % (d.rstrip('/'), c))
    if d in ('wb/', 'text/', 'data/', 'fonts/', 'bar/') and c == 0:
        core_ok = False
if core_ok:
    out('PASS', 'resources.counts: %s files' % ', '.join(count_parts))
else:
    out('FAIL', 'resources.counts: missing/empty core resource dir (%s)' % ', '.join(count_parts))
sys.exit(0)
PYRES
RES_RC=$?
process_results "$WORKDIR/res.res"
report_crash "$RES_RC" "$WORKDIR/res.err" "resource check"

# ---------------------------------------------------------------------------
# 6. Dev junk check: fail on .git/.DS_Store; warn on other dev/build junk
# ---------------------------------------------------------------------------
"$PY" - "$IPA" "$APP_ROOT" > "$WORKDIR/junk.res" 2> "$WORKDIR/junk.err" <<'PYJUNK'
import sys, zipfile

ipa, approot = sys.argv[1], sys.argv[2]

def out(tag, msg):
    print(tag + '|' + msg)

try:
    z = zipfile.ZipFile(ipa, 'r')
    names = z.namelist()
except Exception as e:
    out('FAIL', 'junk: cannot read IPA zip: %s' % e)
    sys.exit(0)

app = approot.rstrip('/') + '/'
git_hits = []
ds_hits = []
swift_hits = []
build_hits = []
for n in names:
    if not n.startswith(app):
        continue
    rel = n[len(app):].rstrip('/')
    if not rel:
        continue
    parts = rel.split('/')
    base = parts[-1]
    if '.git' in parts:
        git_hits.append(rel)
    if base == '.DS_Store':
        ds_hits.append(rel)
    if 'Sources' in parts or base.endswith('.swift'):
        swift_hits.append(rel)
    if (any(p in ('build', '.build', 'DerivedData', '__MACOSX') for p in parts) or
            base.endswith(('.o', '.swiftmodule', '.xcuserstate')) or
            '.dSYM' in parts or base == '.gitignore'):
        build_hits.append(rel)

def sample(lst, limit=5):
    shown = sorted(set(lst))[:limit]
    more = len(set(lst)) - len(shown)
    txt = ', '.join(shown)
    if more > 0:
        txt += ', ... (+%d more)' % more
    return txt

if git_hits or ds_hits:
    bits = []
    if git_hits:
        bits.append('.git entries=%d [%s]' % (len(set(git_hits)), sample(git_hits)))
    if ds_hits:
        bits.append('.DS_Store entries=%d [%s]' % (len(set(ds_hits)), sample(ds_hits)))
    out('FAIL', 'junk.fail: found inside app: ' + '; '.join(bits))
else:
    out('PASS', 'junk.fail: no .git or .DS_Store entries inside app')

if swift_hits or build_hits:
    bits = []
    if swift_hits:
        bits.append('Sources/swift entries=%d [%s]' % (len(set(swift_hits)), sample(swift_hits)))
    if build_hits:
        bits.append('build-artifact entries=%d [%s]' % (len(set(build_hits)), sample(build_hits)))
    out('WARN', 'junk.warn: dev junk inside app (warn only): ' + '; '.join(bits))
else:
    out('PASS', 'junk.warn: no Sources/*.swift or build artifacts inside app')
sys.exit(0)
PYJUNK
JUNK_RC=$?
process_results "$WORKDIR/junk.res"
report_crash "$JUNK_RC" "$WORKDIR/junk.err" "junk check"

print_summary
if [ "$FAIL" -ne 0 ]; then
    exit 1
fi
exit 0
