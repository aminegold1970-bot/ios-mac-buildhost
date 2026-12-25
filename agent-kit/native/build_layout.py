#!/usr/bin/env python3
"""Build the native app's bar scene data from the original map dumps + Reflux Index.
Outputs Resources/bar/bar_layout.json, bar_assets.json, bar_meta.json and need/needed_files.txt."""
import json, os, re, sys

HOME = '/var/jb/tmp/goddess'
RAW = '/tmp/bar.raw'  # bar.umap dump made on the phone (json command output)
IDX = json.load(open(HOME + '/reflux-player/Player/Content/Pack/Index.json'))
OUT = HOME + '/native/Resources/bar'
os.makedirs(OUT, exist_ok=True)
os.makedirs(HOME + '/need', exist_ok=True)

raw_lines = open(RAW).read().split('\n')
raw = json.loads('\n'.join(raw_lines[2:]))

def byref(r):
    if isinstance(r, dict) and 'ObjectPath' in r:
        p = r['ObjectPath']; tail = p.rsplit('.', 1)[-1]
        if tail.isdigit() and int(tail) < len(raw) and (p.startswith('PUKEY_') or p.startswith('/Game/')):
            # numeric suffix means export index within the package dump
            return raw[int(tail)]
    return None

def prop(e): return (e or {}).get('Properties') or {}
def num(v, d=0.0): return float(v) if isinstance(v, (int, float)) else d
def vec(v, keys=('X', 'Y', 'Z'), s=1.0):
    if not isinstance(v, dict): return [0.0, 0.0, 0.0]
    return [round(num(v.get(keys[i])) * s, 4) for i in range(3)]
def rot(v):
    if not isinstance(v, dict): return [0.0, 0.0, 0.0]
    return [round(num(v.get('Pitch')), 4), round(num(v.get('Yaw')), 4), round(num(v.get('Roll')), 4)]
def asset_path(r):
    """Object ref dict -> /Game/... path without .ObjectName suffix"""
    if isinstance(r, dict):
        p = r.get('ObjectPath')
        if isinstance(p, str):
            # /Game/X/Y.Name.0 -> /Game/X/Y
            if p.startswith('/Game/'):
                base = p.split('.')[0] if p.count('.') >= 1 else p
                # strip trailing .Name if present before final .0
                parts = p.split('.')
                if len(parts) >= 3:
                    return parts[0]
                if len(parts) == 2:
                    return parts[0]
                return p
            return p
    if isinstance(r, str):
        return r.split('.')[0] if r.startswith('/Game/') else r
    return None

def name_of(p):
    return p.split('/')[-1] if p else None

# ---------------- actors from Bar.umap ----------------
actors = []
for a in raw:
    t = a['Type']; p = prop(a)
    if t != 'StaticMeshActor':
        continue
    c = byref(p.get('StaticMeshComponent') or p.get('RootComponent'))
    cp = prop(c)
    mesh = asset_path(cp.get('StaticMesh'))
    if not mesh:
        mesh = asset_path(p.get('StaticMesh'))
    mats = []
    for m in (cp.get('OverrideMaterials') or []):
        mp = asset_path(m)
        if mp and not mp.startswith('/Game/Bacchus/Maps/'):
            mats.append(mp)
        else:
            mats.append(None)
    key = a['Name'] + '.' + (c or {}).get('Name', '')
    ent = IDX['level'].get(key, {})
    imats = ent.get('mats', [])
    if imats and len(imats) >= len(mats):
        # index has the resolved material paths for this actor
        merged = list(imats)
        for i, m in enumerate(mats):
            if i < len(merged) and (not merged[i] or merged[i] == '' or merged[i] is None):
                merged[i] = m
        mats = merged
    tags = p.get('Tags') or []
    if not tags and c is not None:
        tags = cp.get('Tags') or []
    folder = p.get('FolderPath') or ''
    hidden = bool(p.get('bHidden', False))
    if cp.get('bVisible') is False:
        hidden = True
    actors.append(dict(
        name=a['Name'], key=key, mesh=mesh, meshName=name_of(mesh), mats=mats,
        loc=vec(cp.get('RelativeLocation')), rot=rot(cp.get('RelativeRotation')),
        scale=vec(cp.get('RelativeScale3D'), s=1.0), defaultScale=(cp.get('RelativeScale3D') is None),
        tags=tags, folder=folder, hidden=hidden,
        castShadow=(cp.get('CastShadow') is not False),
        label=p.get('ActorLabel') or '',
    ))

# ---------------- lights ----------------
lights = []
for a in raw:
    t = a['Type']
    if t not in ('SpotLight', 'PointLight', 'DirectionalLight'):
        continue
    p = prop(a)
    c = byref(p.get('LightComponent') or p.get('RootComponent'))
    cp = prop(c)
    col = cp.get('LightColor') or {}
    I = cp.get('Intensity'); I = float(I) if isinstance(I, (int, float)) else 0.0
    # disabled intensities are 0; visibility on actor/component
    vis = cp.get('bVisible')
    if vis is None:
        vis = not bool(p.get('bHidden', False))
    lights.append(dict(
        name=a['Name'], kind=t.lower(), tags=p.get('Tags') or [],
        loc=vec(cp.get('RelativeLocation')), rot=rot(cp.get('RelativeRotation')),
        intensity=I, intensityUnits=str(cp.get('IntensityUnits') or ''),
        color=[num(col.get('R')), num(col.get('G')), num(col.get('B'))],
        outerCone=cp.get('OuterConeAngle'), innerCone=cp.get('InnerConeAngle'),
        attenuation=cp.get('AttenuationRadius'), sourceRadius=cp.get('SourceRadius'),
        sourceLength=cp.get('SourceLength'),
        inverseSquared=cp.get('bUseInverseSquaredFalloff'),
        castShadows=cp.get('CastShadows'), visible=bool(vis),
        falloff=cp.get('LightFalloffExponent'), temp=cp.get('Temperature'),
        useTemp=cp.get('bUseTemperature'),
    ))

# ---------------- post process volumes ----------------
pp = []
for a in raw:
    if a['Type'] != 'PostProcessVolume':
        continue
    p = prop(a); s = p.get('Settings') or {}
    bl = []
    for b in ((s.get('WeightedBlendables') or {}).get('Array') or []):
        o = b.get('Object') or {}
        bl.append(dict(weight=b.get('Weight'), name=o.get('ObjectName'), path=str(o.get('ObjectPath', '')).split('.')[0]))
    pp.append(dict(
        name=a['Name'], tags=p.get('Tags') or [],
        enabled=bool(p.get('bEnabled', True)) if p.get('bEnabled') is not None else True,
        unbound=bool(p.get('bUnbound', True)), priority=num(p.get('Priority'), 0.0),
        blendables=bl, settings={k: v for k, v in s.items() if not k.startswith('bOverride_') and k != 'WeightedBlendables'},
    ))

# camera & femme
camera = None; femme = None
for a in raw:
    p = prop(a)
    if a['Type'] == 'CameraActor':
        c = byref(p.get('RootComponent')); cc = byref(p.get('CameraComponent'))
        camera = dict(loc=vec(prop(c).get('RelativeLocation')), rot=rot(prop(c).get('RelativeRotation')), fov=prop(cc).get('FieldOfView'))
    if a['Type'] == 'DGFemme':
        c = byref(p.get('RootComponent')); cp = prop(c)
        sc = vec(cp.get('RelativeScale3D'), s=1.0)
        if all(v == 0 for v in sc): sc = [1.0, 1.0, 1.0]
        femme = dict(loc=vec(cp.get('RelativeLocation')), rot=rot(cp.get('RelativeRotation')), scale=sc,
                     mats=[asset_path(m) for m in (cp.get('OverrideMaterials') or [])])

# ---------------- asset resolution ----------------
needed = set()
mesh_files = {}
for m in sorted(set(a['mesh'] for a in actors if a['mesh'])):
    if m.startswith('/Engine/'):
        continue
    rel = 'Game/' + m[len('/Game/'):] + '.glb'
    mesh_files[m] = rel
    needed.add(rel)

def resolve_tex(tp):
    """texture path -> info or None"""
    if not tp or not isinstance(tp, str) or not tp.startswith('/Game/'):
        return None
    meta = IDX['tex'].get(tp)
    rel = 'Game/' + tp[len('/Game/'):] + '.dgt'
    return dict(file=rel, srgb=bool(meta.get('srgb', True)) if meta else True,
                comp=(meta or {}).get('comp', ''), group=(meta or {}).get('group', ''),
                cc=(meta or {}).get('cc', ''), known=meta is not None)

def resolve_mat(mp, depth=0):
    if not mp or depth > 3:
        return None
    e = IDX['mi'].get(mp) or IDX['mat'].get(mp)
    if not e:
        return None
    tex = {}
    for k, tp in (e.get('tex') or {}).items():
        ti = resolve_tex(tp)
        if ti and ti['known']:
            tex[k] = ti
            needed.add(ti['file'])
    return dict(tex=tex) if tex else None

materials = {}
missing_mats = []
for a in actors:
    if not a['mesh'] or a['mesh'].startswith('/Engine/'):
        continue
    ments = IDX['mesh'].get(a['mesh'], {}).get('mats', [])
    if not a['mats']:
        a['mats'] = [m for m in ments if m] or []
    for i, mp in enumerate(a['mats']):
        if not mp:
            continue
        if mp not in materials:
            r = resolve_mat(mp)
            if r:
                materials[mp] = r
            else:
                # fall back to the mesh's own default material for this slot
                alt = None
                if i < len(ments) and ments[i] and ments[i] != mp:
                    alt = resolve_mat(ments[i])
                if alt:
                    r = alt
                else:
                    r = dict(tex={})
                materials[mp] = r
                missing_mats.append(dict(mat=mp, mesh=a['mesh'], slot=i, fallback=(i < len(ments) and ments[i]) or None))
        # count only once per actor? fine

# femme material texture (movie placeholder; renderer overlays real Fam movie)
femme_mats = {}
for mp in (femme or {}).get('mats', []):
    if not mp: continue
    e = IDX['mi'].get(mp) or IDX['mat'].get(mp) or {}
    femme_mats[mp] = dict(tex={k: v for k, v in (e.get('tex') or {}).items()})

# ---------------- original level meta (PP Event, fog, warp) ----------------
MAPS = HOME + '/maps_src/'
def load_map(n): return json.loads('\n'.join(open(MAPS + n + '.raw').read().split('\n')[1:]))
def mapref(j, r):
    if isinstance(r, dict) and 'ObjectPath' in r:
        t = r['ObjectPath'].rsplit('.', 1)[-1]
        if t.isdigit() and int(t) < len(j): return j[int(t)]
    return None
def mprop(e): return (e or {}).get('Properties') or {}

# Event PP volumes from original Light_Event000
orig_ev_pp = []
try:
    j = load_map('LV_Sandbox_MainGame_Light_Event000')
    for a in j:
        if a['Type'] == 'PostProcessVolume':
            p = mprop(a); s = p.get('Settings') or {}
            bl = []
            for b in ((s.get('WeightedBlendables') or {}).get('Array') or []):
                o = b.get('Object') or {}
                bl.append(dict(weight=b.get('Weight'), name=o.get('ObjectName'), path=str(o.get('ObjectPath', '')).split('.')[0]))
            orig_ev_pp.append(dict(name=a['Name'], tags=p.get('Tags') or [], settings=s,
                                   blendables=bl, enabled=bool(p.get('bEnabled', True)) if p.get('bEnabled') is not None else True,
                                   priority=num(p.get('Priority'), 0.0), unbound=bool(p.get('bUnbound', True))))
except Exception as e:
    print('orig ev pp error', e)

# Fog event params from BP_SRS_Fog_C
fog_ev = {}
try:
    j = load_map('LV_Sandbox_MainGame_Fog_Event000')
    for a in j:
        if a['Type'] == 'BP_SRS_Fog_C':
            p = mprop(a)
            fog_ev = {k: v for k, v in p.items() if k not in ('RootComponent', 'DefaultSceneRoot', 'BlueprintCreatedComponents')}
        if a['Type'] == 'PostProcessVolume':
            s = mprop(a).get('Settings') or {}
            fog_ev['pp'] = {k: v for k, v in s.items() if not k.startswith('bOverride_')}
except Exception as e:
    print('fog error', e)

meta = dict(
    eventPP=orig_ev_pp,
    fogEvent=fog_ev,
    # original OP_EnterBar warp (BP_WarpPoint_C_4 in LV_Sandbox_MainGame_GamePlay), eye height added by camera code
    warp=dict(loc=[539.5514, 17.66026, 4.001085], rot=[0.0, -160.0, 0.0], eyeHeight=166.0),
    fam=dict(loc=[100.0, -133.0, 170.0], rot=[0.0, -90.0, 0.0],
             size=[2.816, 1.584, 1.0]),  # DGFemme.cpp plane size (m? ue units? see DGFemme.cpp)
    playerStart=dict(loc=[0.0, -20.0, 170.0], rot=[0.0, -90.0, 0.0]),
)
# Warp actual transform from GamePlay dump if available
try:
    j = load_map('LV_Sandbox_MainGame_GamePlay')
    for a in j:
        if a['Type'] == 'BP_WarpPoint_C' and 'OP_EnterBar' in (mprop(a).get('Tags') or []):
            c = mapref(j, mprop(a).get('RootComponent')); cp = mprop(c)
            loc = cp.get('RelativeLocation') or {}; rr = cp.get('RelativeRotation') or {}
            meta['warp'] = dict(loc=[num(loc.get('X')), num(loc.get('Y')), num(loc.get('Z'))],
                                rot=[num(rr.get('Pitch')), num(rr.get('Yaw')), num(rr.get('Roll'))], eyeHeight=166.0)
except Exception as e:
    print('warp error', e)

layout = dict(version=2, camera=camera, femme=femme, actors=actors, lights=lights, pp=pp)
json.dump(layout, open(OUT + '/bar_layout.json', 'w'), separators=(',', ':'))
json.dump(dict(materials=materials, femmeMats=femme_mats, missing=missing_mats), open(OUT + '/bar_assets.json', 'w'), separators=(',', ':'))
json.dump(meta, open(OUT + '/bar_meta.json', 'w'), separators=(',', ':'))

open(HOME + '/need/needed_files.txt', 'w').write('\n'.join(sorted(needed)) + '\n')
print('actors', len(actors), 'visible-builtin', sum(1 for a in actors if not a['hidden']))
print('meshes', len(mesh_files), 'textures', sum(1 for x in needed if x.endswith('.dgt')), 'files total', len(needed))
print('materials resolved', len(materials), 'with tex', sum(1 for v in materials.values() if v['tex']), 'missing', len(missing_mats))
from collections import Counter
print('missing mats:', Counter(m['mat'] for m in missing_mats))
print('eventPP', [(p['name'], p['tags'], list(p['settings'].keys())[:6]) for p in orig_ev_pp])
print('fog keys', list(fog_ev.keys()))
print('meta warp', meta['warp'])
