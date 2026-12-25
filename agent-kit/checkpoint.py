#!/usr/bin/env python3
"""Periodic checkpoint/restore for agent workflow workspaces (stdlib only).

State is stored as assets on the GitHub release tagged ``agent-state``:
  - state-<agent>-<ts>.json          manifest (latest complete snapshot)
  - state-<agent>-<ts>-pNN.tgz       tar.gz parts with changed/new files

Snapshots are incremental during a run (unchanged files are reused from
earlier parts) and always self-contained relative to the pristine workspace
baseline created by ``prepare_baseline``.  Everything changed or newly added
in the workspace, ~/Downloads, and the OpenCode session database is captured,
so a dead runner can be resumed by the next run for the same agent.
"""
import hashlib
import json
import os
import re
import shutil
import sqlite3
import tarfile
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path, PurePosixPath

RELEASE_TAG = "agent-state"
RELEASE_NAME = "Agent state checkpoints"
STATE_KEY = "state/opencode/opencode.db"
PART_TARGET = 192 * 1024 * 1024          # target size per uploaded part
MAX_PART = 1900 * 1024 * 1024             # GitHub release asset hard limit (~2 GB)
KEEP_LAST = 1                             # manifests kept per agent (latest)


def _log(msg):
    print(f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] [checkpoint] {msg}", flush=True)


def temp_root():
    root = Path(os.environ.get("RUNNER_TEMP") or tempfile.gettempdir()) / "dg-checkpoints"
    root.mkdir(parents=True, exist_ok=True)
    return root


def _baseline_path(agent):
    return temp_root() / f"baseline-{agent}.json"


def _state_path(agent):
    return temp_root() / f"state-{agent}.json"


def _sha256_file(path, bufsize=1024 * 1024):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            b = f.read(bufsize)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def _load_json(path, default=None):
    try:
        return json.loads(Path(path).read_text())
    except Exception:
        return default


def _save_json(path, data):
    p = Path(path)
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_suffix(p.suffix + ".tmp")
    tmp.write_text(json.dumps(data, sort_keys=True))
    os.replace(tmp, p)


def _iter_tree(root, prefix):
    root = Path(root)
    if not root.is_dir():
        return
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in (".git",)]
        for fn in filenames:
            p = Path(dirpath) / fn
            try:
                if p.is_symlink() or not p.is_file():
                    continue
                rel = p.relative_to(root).as_posix()
            except Exception:
                continue
            yield prefix + rel, p


def _iter_current(work):
    yield from _iter_tree(work, "workspace/")
    yield from _iter_tree(Path.home() / "Downloads", "home/Downloads/")


def _safe_rel(rel):
    pp = PurePosixPath(rel)
    return (not pp.is_absolute()) and all(part not in ("..", "") for part in pp.parts)


def _key_to_path(key, work, home=None):
    home = Path(home) if home else Path.home()
    if key.startswith("workspace/"):
        rel = key[len("workspace/"):]
        if not _safe_rel(rel):
            raise ValueError(f"unsafe checkpoint path: {key!r}")
        return Path(work) / rel
    if key.startswith("home/"):
        rel = key[len("home/"):]
        if not _safe_rel(rel):
            raise ValueError(f"unsafe checkpoint path: {key!r}")
        return home / rel
    if key == STATE_KEY:
        return home / ".local/share/opencode/opencode.db"
    raise ValueError(f"unknown checkpoint key: {key!r}")


def prepare_baseline(work, agent):
    """Record the pristine (pre-restore) workspace state used for delta detection."""
    work = Path(work).resolve()
    entries = {}
    for key, p in _iter_current(work):
        try:
            st = p.stat()
            entries[key] = {
                "size": st.st_size,
                "mtime": st.st_mtime_ns,
                "sha256": _sha256_file(p),
            }
        except Exception as e:
            _log(f"baseline skip {key}: {e}")
    _save_json(_baseline_path(agent), entries)
    _log(f"baseline recorded agent={agent} files={len(entries)}")
    return entries


def _backup_state_db(temp_dir):
    src = Path.home() / ".local/share/opencode/opencode.db"
    if not src.is_file():
        return None
    dst = Path(temp_dir) / f"opencode-{os.getpid()}-{int(time.time() * 1000)}.db"
    try:
        dst.unlink()
    except Exception:
        pass
    for attempt in range(3):
        try:
            s = sqlite3.connect(str(src), timeout=10)
            d = sqlite3.connect(str(dst))
            try:
                s.backup(d)
            finally:
                d.close()
                s.close()
            return dst
        except Exception as e:
            try:
                if dst.exists():
                    dst.unlink()
            except Exception:
                pass
            if attempt == 2:
                _log(f"sqlite backup failed: {e}")
            time.sleep(0.5)
    try:
        shutil.copy2(src, dst)
        return dst
    except Exception:
        return None


def _scan_changes(work, baseline):
    current = {}
    for key, p in _iter_current(work):
        try:
            current[key] = (p, p.stat())
        except Exception:
            continue
    changed = []
    for key, (p, st) in current.items():
        b = baseline.get(key)
        if b and b.get("size") == st.st_size and b.get("mtime") == st.st_mtime_ns:
            continue
        try:
            digest = _sha256_file(p)
        except Exception:
            continue
        if b and b.get("sha256") == digest:
            continue
        changed.append({"key": key, "path": str(p), "size": st.st_size, "sha256": digest})
    deleted = [k for k in baseline.keys() if k not in current]
    return changed, sorted(deleted)


# ---------------------------------------------------------------------------
# GitHub release asset store
# ---------------------------------------------------------------------------
class GitHubReleaseStore:
    def __init__(self, repo, token):
        self.repo = repo
        self.token = token
        self.api = "https://api.github.com"
        self.release = None

    def _headers(self, extra=None):
        h = {
            "Authorization": "Bearer " + self.token,
            "Accept": "application/vnd.github+json",
            "User-Agent": "dg-agent-checkpoint",
            "X-GitHub-Api-Version": "2022-11-28",
        }
        if extra:
            h.update(extra)
        return h

    def _json(self, method, url, payload=None, timeout=60):
        data = json.dumps(payload).encode() if payload is not None else None
        headers = self._headers({"Content-Type": "application/json"} if data is not None else None)
        req = urllib.request.Request(url, data=data, method=method, headers=headers)
        with urllib.request.urlopen(req, timeout=timeout) as r:
            body = r.read()
        return json.loads(body) if body else None

    def get_release(self, create=False):
        if self.release is not None:
            return self.release
        url = f"{self.api}/repos/{self.repo}/releases/tags/{RELEASE_TAG}"
        try:
            rel = self._json("GET", url)
        except urllib.error.HTTPError as e:
            if e.code != 404:
                raise
            if not create:
                return None
            try:
                rel = self._json(
                    "POST", f"{self.api}/repos/{self.repo}/releases",
                    {"tag_name": RELEASE_TAG, "name": RELEASE_NAME, "prerelease": True,
                     "body": "Automatic periodic checkpoints of agent workspaces/downloads "
                             "(used by agent.yml / action_runner.py)."})
            except urllib.error.HTTPError as e2:
                if e2.code == 422:
                    rel = self._json("GET", url)
                else:
                    raise
        self.release = rel
        return rel

    def list_assets(self):
        rel = self.get_release(create=False)
        if not rel:
            return []
        out = []
        page = 1
        while True:
            chunk = self._json(
                "GET",
                f"{self.api}/repos/{self.repo}/releases/{rel['id']}/assets?per_page=100&page={page}")
            if not chunk:
                break
            out.extend(chunk)
            if len(chunk) < 100:
                break
            page += 1
        return out

    def upload_asset(self, name, path, content_type="application/octet-stream"):
        rel = self.get_release(create=True)
        path = Path(path)
        size = path.stat().st_size
        url = (f"https://uploads.github.com/repos/{self.repo}/releases/{rel['id']}"
               f"/assets?name={urllib.parse.quote(name)}")
        last_err = None
        for attempt in range(1, 4):
            try:
                with open(path, "rb") as f:
                    headers = self._headers({
                        "Content-Type": content_type,
                        "Content-Length": str(size),
                    })
                    req = urllib.request.Request(url, data=f, method="POST", headers=headers)
                    with urllib.request.urlopen(req, timeout=900) as r:
                        return json.loads(r.read())
            except urllib.error.HTTPError as e:
                body = ""
                try:
                    body = e.read().decode("utf-8", "ignore")[:300]
                except Exception:
                    pass
                last_err = f"HTTP {e.code} {body}"
                if e.code in (401, 403, 404, 422):
                    raise RuntimeError(f"upload {name} failed: {last_err}")
            except Exception as e:
                last_err = str(e)
            _log(f"upload {name} attempt {attempt} failed: {last_err}; retrying")
            time.sleep(2 * attempt)
        raise RuntimeError(f"upload {name} failed: {last_err}")

    def download_asset(self, asset, dest):
        url = asset.get("url") or asset.get("browser_download_url")
        headers = {
            "Authorization": "Bearer " + self.token,
            "Accept": "application/octet-stream",
            "User-Agent": "dg-agent-checkpoint",
        }
        last_err = None
        for attempt in range(1, 4):
            try:
                req = urllib.request.Request(url, headers=headers)
                with urllib.request.urlopen(req, timeout=900) as r, open(dest, "wb") as f:
                    shutil.copyfileobj(r, f, 1024 * 1024)
                return
            except urllib.error.HTTPError as e:
                last_err = f"HTTP {e.code}"
                if e.code in (401, 403, 404):
                    raise RuntimeError(f"download {asset.get('name')} failed: {last_err}")
            except Exception as e:
                last_err = str(e)
            _log(f"download {asset.get('name')} attempt {attempt} failed: {last_err}; retrying")
            time.sleep(2 * attempt)
        raise RuntimeError(f"download {asset.get('name')} failed: {last_err}")

    def delete_asset(self, asset_id):
        try:
            self._json("DELETE",
                       f"{self.api}/repos/{self.repo}/releases/assets/{asset_id}", timeout=60)
            return True
        except Exception as e:
            _log(f"delete asset {asset_id} failed: {e}")
            return False


# ---------------------------------------------------------------------------
# Checkpointer (runs in a background thread while OpenCode works)
# ---------------------------------------------------------------------------
class Checkpointer:
    def __init__(self, work, agent, unit, store, interval=120):
        self.work = Path(work).resolve()
        self.agent = agent
        self.unit = unit
        self.store = store
        self.interval = max(15, int(interval))
        self.baseline = _load_json(_baseline_path(agent), {}) or {}
        st = _load_json(_state_path(agent), {}) or {}
        self.uploaded = st.get("uploaded", {}) if isinstance(st, dict) else {}
        self.parts_meta = st.get("parts", {}) if isinstance(st, dict) else {}
        self.last_digest = st.get("last_digest", "") if isinstance(st, dict) else ""
        self.lock = threading.Lock()
        self.stop_event = threading.Event()
        self.thread = None
        self._stopped = False

    def start(self):
        if self.thread and self.thread.is_alive():
            return
        self.thread = threading.Thread(target=self._loop, name="dg-checkpoint", daemon=True)
        self.thread.start()
        _log(f"started agent={self.agent} interval={self.interval}s")

    def _loop(self):
        while not self.stop_event.wait(self.interval):
            try:
                self.checkpoint_once()
            except Exception as e:
                _log(f"checkpoint error: {e}")

    def stop(self, final=True):
        if self._stopped:
            return
        self._stopped = True
        self.stop_event.set()
        if self.thread and self.thread.is_alive():
            self.thread.join(timeout=5)
        if final:
            try:
                self.checkpoint_once()
            except Exception as e:
                _log(f"final checkpoint error: {e}")

    def _save_state(self):
        _save_json(_state_path(self.agent), {
            "uploaded": self.uploaded,
            "parts": self.parts_meta,
            "last_digest": self.last_digest,
        })

    def checkpoint_once(self):
        with self.lock:
            return self._checkpoint_locked()

    def _checkpoint_locked(self):
        temp_dir = temp_root()
        changed, deleted = _scan_changes(self.work, self.baseline)

        state_tmp = _backup_state_db(temp_dir)
        entries = list(changed)
        state_sha = ""
        if state_tmp:
            try:
                state_sha = _sha256_file(state_tmp)
                entries.append({
                    "key": STATE_KEY,
                    "path": str(state_tmp),
                    "size": state_tmp.stat().st_size,
                    "sha256": state_sha,
                })
            except Exception as e:
                _log(f"state db hash failed: {e}")
                state_tmp = None

        # Digest of the logical state (what would be restored).
        digest_src = json.dumps({
            "files": sorted((e["key"], e["sha256"]) for e in entries),
            "deleted": deleted,
        }, sort_keys=True)
        digest = hashlib.sha256(digest_src.encode()).hexdigest()
        if digest == self.last_digest and digest_src == '{"deleted": [], "files": []}':
            return False
        # If nothing changed relative to the pristine baseline and we already
        # have a saved manifest for this exact state, skip redundant uploads.
        if digest == self.last_digest:
            return False
        if not entries and not deleted:
            return False

        ts = int(time.time() * 1000)
        parts_dir = Path(temp_dir) / f"parts-{self.agent}-{ts}"
        parts_dir.mkdir(parents=True, exist_ok=True)

        files_manifest = {}
        new_entries = []
        for e in entries:
            meta = self.uploaded.get(e["sha256"])
            if meta and meta.get("part") in self.parts_meta:
                files_manifest[e["key"]] = {
                    "part": meta["part"],
                    "member": meta.get("member", e["key"]),
                    "sha256": e["sha256"],
                    "size": e["size"],
                }
            else:
                new_entries.append(e)

        new_entries.sort(key=lambda x: x["key"])
        groups = []
        cur = []
        cur_size = 0
        for e in new_entries:
            sz = e["size"]
            if cur and cur_size + sz > PART_TARGET:
                groups.append(cur)
                cur = []
                cur_size = 0
            cur.append(e)
            cur_size += sz
        if cur:
            groups.append(cur)

        uploaded_now = {}
        uploaded_parts_now = {}
        part_names = []
        try:
            for idx, group in enumerate(groups, 1):
                part_name = f"state-{self.agent}-{ts}-p{idx:02d}.tgz"
                part_path = parts_dir / part_name
                written = []
                with tarfile.open(part_path, "w:gz", compresslevel=1) as tf:
                    for e in group:
                        src = Path(e["path"])
                        if not src.is_file():
                            continue
                        if src.stat().st_size > MAX_PART:
                            _log(f"SKIP too large for release asset: {e['key']} "
                                 f"({src.stat().st_size} bytes)")
                            continue
                        ti = tf.gettarinfo(str(src), arcname=e["key"])
                        ti.uid = 0
                        ti.gid = 0
                        ti.uname = ""
                        ti.gname = ""
                        with open(src, "rb") as f:
                            tf.addfile(ti, f)
                        written.append(e)
                if not written:
                    try:
                        part_path.unlink()
                    except Exception:
                        pass
                    continue
                part_size = part_path.stat().st_size
                part_sha = _sha256_file(part_path)
                _log(f"uploading {part_name} ({part_size/1048576:.2f} MiB, "
                     f"{len(written)} files)")
                self.store.upload_asset(part_name, part_path)
                part_names.append(part_name)
                uploaded_parts_now[part_name] = {"sha256": part_sha, "size": part_size}
                for e in written:
                    files_manifest[e["key"]] = {
                        "part": part_name,
                        "member": e["key"],
                        "sha256": e["sha256"],
                        "size": e["size"],
                    }
                    uploaded_now[e["sha256"]] = {"part": part_name, "member": e["key"]}

            if not files_manifest and not deleted:
                return False

            manifest_name = f"state-{self.agent}-{ts}.json"
            parts_used = {}
            for info in files_manifest.values():
                pn = info["part"]
                if pn in uploaded_parts_now:
                    parts_used[pn] = uploaded_parts_now[pn]
                elif pn in self.parts_meta:
                    parts_used[pn] = self.parts_meta[pn]
                else:
                    parts_used[pn] = {"sha256": "", "size": 0}
            manifest = {
                "version": 2,
                "agent": self.agent,
                "unit": self.unit,
                "ts": ts,
                "created_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(ts / 1000.0)),
                "run_id": os.environ.get("DG_RUN_ID", ""),
                "run_number": os.environ.get("DG_RUN_NUMBER", ""),
                "files": dict(sorted(files_manifest.items())),
                "deleted": deleted,
                "parts": parts_used,
            }
            manifest_path = parts_dir / manifest_name
            manifest_path.write_text(json.dumps(manifest, sort_keys=True, indent=1))
            _log(f"uploading {manifest_name} ({len(files_manifest)} files, "
                 f"{len(deleted)} deleted, {len(parts_used)} parts)")
            self.store.upload_asset(manifest_name, manifest_path,
                                    content_type="application/json")

            self.uploaded.update(uploaded_now)
            self.parts_meta.update(uploaded_parts_now)
            self.last_digest = digest
            self._save_state()
            self._prune(ts, manifest_name, set(parts_used.keys()))
            _log(f"checkpoint saved agent={self.agent} ts={ts} files={len(files_manifest)} "
                 f"deleted={len(deleted)} new_parts={len(part_names)}")
            return True
        except Exception as e:
            # Best-effort cleanup of parts uploaded before the failure; no manifest
            # was recorded, so they are unreferenced.
            _log(f"checkpoint failed, cleaning up: {e}")
            try:
                assets = {a.get("name"): a for a in self.store.list_assets()}
                for pn in parts_used_names(part_names):
                    a = assets.get(pn)
                    if a:
                        self.store.delete_asset(a.get("id"))
            except Exception:
                pass
            raise
        finally:
            shutil.rmtree(parts_dir, ignore_errors=True)
            if state_tmp:
                try:
                    state_tmp.unlink()
                except Exception:
                    pass

    def _prune(self, ts, manifest_name, referenced_parts):
        try:
            assets = self.store.list_assets()
        except Exception as e:
            _log(f"prune list failed: {e}")
            return
        rx = re.compile(r"^state-" + re.escape(self.agent) + r"-(\d+)(?:-p\d+)?\.(?:json|tgz)$")
        keep = set(referenced_parts) | {manifest_name}
        removed = 0
        for a in assets:
            name = a.get("name", "")
            m = rx.match(name)
            if not m:
                continue
            if name in keep:
                continue
            if int(m.group(1)) <= ts:
                if self.store.delete_asset(a.get("id")):
                    removed += 1
        if removed:
            _log(f"pruned {removed} old asset(s) for {self.agent}")


def parts_used_names(names):
    return list(names)


# ---------------------------------------------------------------------------
# Restore
# ---------------------------------------------------------------------------
def restore_latest(work, agent, repo, token):
    """Download and apply the newest checkpoint manifest for ``agent``.

    Returns a dict with ``restored`` (bool) and metadata. Never raises.
    """
    if not repo or not token:
        return {"restored": False, "reason": "no repo/token"}
    store = GitHubReleaseStore(repo, token)
    try:
        rel = store.get_release(create=False)
        if not rel:
            _log("no agent-state release yet; starting fresh")
            return {"restored": False, "reason": "no release"}
        assets = store.list_assets()
        rx = re.compile(r"^state-" + re.escape(agent) + r"-(\d+)\.json$")
        manifests = []
        for a in assets:
            m = rx.match(a.get("name", ""))
            if m:
                manifests.append((int(m.group(1)), a))
        if not manifests:
            _log(f"no checkpoint manifest for {agent}; starting fresh")
            return {"restored": False, "reason": "no manifest"}
        manifests.sort(key=lambda x: x[0], reverse=True)
        ts, man_asset = manifests[0]
        tmp_dir = temp_root() / f"restore-{agent}-{int(time.time())}"
        tmp_dir.mkdir(parents=True, exist_ok=True)
        try:
            man_path = tmp_dir / "manifest.json"
            store.download_asset(man_asset, man_path)
            manifest = json.loads(man_path.read_text())
            if manifest.get("agent") != agent:
                raise RuntimeError("manifest agent mismatch")
            files = manifest.get("files", {})
            deleted = manifest.get("deleted", [])
            assets_by_name = {a.get("name"): a for a in assets}
            parts_needed = sorted({info["part"] for info in files.values()})
            part_paths = {}
            for pn in parts_needed:
                a = assets_by_name.get(pn)
                if not a:
                    raise RuntimeError(f"missing checkpoint part asset: {pn}")
                p = tmp_dir / pn
                store.download_asset(a, p)
                pm = manifest.get("parts", {}).get(pn, {})
                want = pm.get("sha256", "")
                if want and _sha256_file(p) != want:
                    raise RuntimeError(f"part checksum mismatch: {pn}")
                part_paths[pn] = p

            work = Path(work).resolve()
            restored_files = 0
            # Apply deletions.
            for key in deleted:
                try:
                    p = _key_to_path(key, work)
                    if key == STATE_KEY:
                        continue
                    if p.is_file() or p.is_symlink():
                        p.unlink()
                except Exception as e:
                    _log(f"delete restore warn {key}: {e}")

            tars = {pn: tarfile.open(p, "r:gz") for pn, p in part_paths.items()}
            state_tmp = None
            try:
                for key, info in sorted(files.items()):
                    pn = info["part"]
                    tf = tars.get(pn)
                    if tf is None:
                        raise RuntimeError(f"missing part {pn} for {key}")
                    try:
                        member = tf.getmember(info.get("member", key))
                    except KeyError:
                        raise RuntimeError(f"member {info.get('member', key)} missing in {pn}")
                    dest = _key_to_path(key, work)
                    if key == STATE_KEY:
                        state_tmp = tmp_dir / "opencode.db.restored"
                        dest_tmp = state_tmp
                    else:
                        dest.parent.mkdir(parents=True, exist_ok=True)
                        dest_tmp = dest.with_name(dest.name + ".dg-restore-tmp")
                    fsrc = tf.extractfile(member)
                    if fsrc is None:
                        raise RuntimeError(f"member {member.name} not extractable")
                    h = hashlib.sha256()
                    with open(dest_tmp, "wb") as out:
                        while True:
                            b = fsrc.read(1024 * 1024)
                            if not b:
                                break
                            h.update(b)
                            out.write(b)
                    want_sha = info.get("sha256", "")
                    if want_sha and h.hexdigest() != want_sha:
                        raise RuntimeError(f"checksum mismatch for {key}")
                    try:
                        os.chmod(dest_tmp, member.mode & 0o777)
                    except Exception:
                        pass
                    if key == STATE_KEY:
                        state_tmp = dest_tmp
                    else:
                        os.replace(dest_tmp, dest)
                        restored_files += 1
            finally:
                for tf in tars.values():
                    try:
                        tf.close()
                    except Exception:
                        pass

            if state_tmp and state_tmp.is_file():
                db_dest = Path.home() / ".local/share/opencode/opencode.db"
                db_dest.parent.mkdir(parents=True, exist_ok=True)
                for suffix in ("-wal", "-shm"):
                    try:
                        Path(str(db_dest) + suffix).unlink()
                    except Exception:
                        pass
                os.replace(state_tmp, db_dest)
                _log("restored OpenCode session database")

            _log(f"restored checkpoint agent={agent} from={man_asset.get('name')} "
                 f"files={restored_files} deleted={len(deleted)} parts={len(part_paths)}")
            return {
                "restored": True,
                "from": man_asset.get("name", ""),
                "ts": ts,
                "files": restored_files,
                "deleted": len(deleted),
            }
        finally:
            shutil.rmtree(tmp_dir, ignore_errors=True)
    except Exception as e:
        _log(f"restore failed for {agent}: {e}")
        return {"restored": False, "reason": str(e)}


def restore_latest_quiet(work, agent):
    repo = os.environ.get("DG_REPO", "")
    token = os.environ.get("DG_CHECKPOINT_TOKEN", "")
    return restore_latest(work, agent, repo, token)


def make_checkpointer(work, agent, unit):
    repo = os.environ.get("DG_REPO", "")
    token = os.environ.get("DG_CHECKPOINT_TOKEN", "")
    if not repo or not token:
        _log("checkpointing disabled (missing DG_REPO / DG_CHECKPOINT_TOKEN)")
        return None
    try:
        interval = int(os.environ.get("DG_CHECKPOINT_INTERVAL", "120"))
    except ValueError:
        interval = 120
    store = GitHubReleaseStore(repo, token)
    return Checkpointer(work, agent, unit, store, interval=interval)
