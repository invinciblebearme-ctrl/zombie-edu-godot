#!/usr/bin/env python3
"""zombie-edu(Unity)의 배경 장면을 Godot에서 쓸 GLB + JSON으로 바꾼다.

Unity를 열지 않고 텍스트로 저장된 장면(.unity)과 메시(.asset)를 직접 읽는다.
- 메시: 장면 안 MeshFilter/MeshRenderer의 메시를 월드 좌표로 구워 정점색 재질 하나로 모은다
- 충돌 상자, 점·방향 조명, 출현 위치, 빛 웅덩이, 안개·주변광 색은 JSON으로 낸다
- 좌표: Unity(왼손) → Godot(오른손)으로 z를 뒤집고, 놀이 공간 중심(-1.5, 2)을 원점으로 옮긴다

사용: python3 tools/unity_env_to_glb.py ~/zombie-edu assets/themes Campground Desert Snow Space Neighborhood
"""
import json
import os
import re
import struct
import sys

import numpy as np

CENTER = (-1.5, 2.0)  # EnvironmentBuilder.Center
FORMAT_SIZE = {0: 4, 1: 2, 2: 1, 3: 1, 4: 2, 5: 2, 6: 1, 7: 1, 8: 2, 9: 2, 10: 4, 11: 4}


def guid_map(assets):
    out = {}
    for root, _, files in os.walk(assets):
        for f in files:
            if f.endswith(".meta"):
                p = os.path.join(root, f)
                with open(p, errors="ignore") as fh:
                    m = re.search(r"^guid: (\w+)", fh.read(400), re.M)
                if m:
                    out[m.group(1)] = p[:-5]
    return out


def docs(text):
    parts = re.split(r"^--- !u!(\d+) &(-?\d+).*$", text, flags=re.M)
    for i in range(1, len(parts), 3):
        yield int(parts[i]), parts[i + 1], parts[i + 2]


def vec(s, keys="xyz"):
    return [float(re.search(k + r": (-?[\d.eE+-]+)", s).group(1)) for k in keys]


def field(body, name):
    m = re.search(r"^\s*" + name + r": (.*)$", body, re.M)
    return m.group(1).strip() if m else None


def ref(s):
    m = re.search(r"fileID: (-?\d+)(?:, guid: (\w+))?", s or "")
    return (m.group(1), m.group(2)) if m else (None, None)


def quat_mat(q):
    x, y, z, w = q
    return np.array([
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
    ])


def trs(p, q, s):
    m = np.eye(4)
    m[:3, :3] = quat_mat(q) @ np.diag(s)
    m[:3, 3] = p
    return m


def read_mesh(path):
    """Unity Mesh(.asset, 텍스트)에서 위치·법선·정점색·삼각형을 읽는다."""
    t = open(path).read()
    count = int(field(t, "m_VertexCount"))
    chans = re.findall(r"- stream: (\d+)\s+offset: (\d+)\s+format: (\d+)\s+dimension: (\d+)", t)
    chans = [tuple(map(int, c)) for c in chans]
    data = bytes.fromhex(re.search(r"_typelessdata: ([0-9a-f]*)", t).group(1))
    # 스트림별 보폭, 스트림은 16바이트 정렬로 차례로 놓인다
    strides = {}
    for st, off, fm, dim in chans:
        if dim:
            strides[st] = max(strides.get(st, 0), off + FORMAT_SIZE[fm] * dim)
    starts, pos = {}, 0
    for st in sorted(strides):
        starts[st] = pos
        pos += strides[st] * count
        pos = (pos + 15) // 16 * 16

    def channel(i):
        if i >= len(chans) or chans[i][3] == 0:
            return None
        st, off, fm, dim = chans[i]
        dt = {0: "<f4", 1: "<f2", 2: "u1"}[fm]
        arr = np.frombuffer(data, dtype=np.uint8, count=strides[st] * count, offset=starts[st]).reshape(count, strides[st])
        raw = arr[:, off:off + FORMAT_SIZE[fm] * dim].copy()
        return raw.view(dt).reshape(count, dim)

    p = channel(0).astype(np.float32)
    n = channel(1)
    c = channel(3)
    ib = bytes.fromhex(re.search(r"m_IndexBuffer: ([0-9a-f]*)", t).group(1))
    idx = np.frombuffer(ib, dtype="<u4" if int(field(t, "m_IndexFormat")) == 1 else "<u2").astype(np.uint32)
    return p, (None if n is None else n.astype(np.float32)), c, idx


def convert(project, out_dir, scene_name, gmap):
    scene = os.path.join(project, "Assets/Scenes/Environments", scene_name + ".unity")
    text = open(scene).read()
    objs, tr, mf, mr, box, light = {}, {}, {}, {}, [], []
    render = {}
    for cls, fid, body in docs(text):
        if cls == 1:
            objs[fid] = {"name": field(body, "m_Name") or "", "active": field(body, "m_IsActive") != "0"}
        elif cls == 4:
            tr[fid] = {
                "go": ref(field(body, "m_GameObject"))[0],
                "p": vec(field(body, "m_LocalPosition")),
                "q": vec(field(body, "m_LocalRotation"), "xyzw"),
                "s": vec(field(body, "m_LocalScale")),
                "father": ref(field(body, "m_Father"))[0],
            }
        elif cls == 33:
            mf[ref(field(body, "m_GameObject"))[0]] = ref(field(body, "m_Mesh"))
        elif cls == 23:
            mats = re.findall(r"guid: (\w+)", body.split("m_Materials:")[1].split("m_StaticBatchInfo")[0])
            mr[ref(field(body, "m_GameObject"))[0]] = {"mats": mats, "enabled": field(body, "m_Enabled") != "0"}
        elif cls == 65:
            box.append({"go": ref(field(body, "m_GameObject"))[0], "c": vec(field(body, "m_Center")), "s": vec(field(body, "m_Size")), "enabled": field(body, "m_Enabled") != "0"})
        elif cls == 108:
            light.append({"go": ref(field(body, "m_GameObject"))[0], "type": int(field(body, "m_Type")), "color": vec(field(body, "m_Color"), "rgb"),
                          "intensity": float(field(body, "m_Intensity")), "range": float(field(body, "m_Range"))})
        elif cls == 104:
            render = {
                "fog": vec(field(body, "m_FogColor"), "rgb"),
                "fog_start": float(field(body, "m_LinearFogStart")),
                "fog_end": float(field(body, "m_LinearFogEnd")),
                "ambient_sky": vec(field(body, "m_AmbientSkyColor"), "rgb"),
                "ambient_equator": vec(field(body, "m_AmbientEquatorColor"), "rgb"),
                "ambient_ground": vec(field(body, "m_AmbientGroundColor"), "rgb"),
            }
    by_go = {t["go"]: fid for fid, t in tr.items()}

    def world(go):
        m = np.eye(4)
        active = True
        fid = by_go.get(go)
        while fid and fid != "0" and fid in tr:
            t = tr[fid]
            m = trs(t["p"], t["q"], t["s"]) @ m
            active = active and objs.get(t["go"], {}).get("active", True)
            fid = t["father"]
        return m, active

    def to_godot(p):
        return [p[0] - CENTER[0], p[1], -(p[2] - CENTER[1])]

    def quat_from(m):
        r = m[:3, :3] / np.linalg.norm(m[:3, :3], axis=0)
        w = np.sqrt(max(0.0, 1 + r[0, 0] + r[1, 1] + r[2, 2])) / 2
        x = np.copysign(np.sqrt(max(0.0, 1 + r[0, 0] - r[1, 1] - r[2, 2])) / 2, r[2, 1] - r[1, 2])
        y = np.copysign(np.sqrt(max(0.0, 1 - r[0, 0] + r[1, 1] - r[2, 2])) / 2, r[0, 2] - r[2, 0])
        z = np.copysign(np.sqrt(max(0.0, 1 - r[0, 0] - r[1, 1] + r[2, 2])) / 2, r[1, 0] - r[0, 1])
        return [-x, -y, z, w]  # z 뒤집기에 맞춘 회전

    P, N, C, I = [], [], [], []
    base = 0
    pools = []
    info = {"render": render, "colliders": [], "lights": [], "spawns": [], "pools": []}
    for go, (mfid, mguid) in mf.items():
        r = mr.get(go)
        if not r or not r["enabled"] or not mguid:
            continue
        m, active = world(go)
        if not active:
            continue
        matname = os.path.basename(gmap.get(r["mats"][0], "")) if r["mats"] else ""
        if matname.startswith("LampPool"):
            mat_text = open(gmap[r["mats"][0]]).read()
            col = vec(re.search(r"_TintColor: (\{[^}]*\})", mat_text).group(1), "rgba")
            sx = float(np.linalg.norm(m[:3, 0]))
            sz = float(np.linalg.norm(m[:3, 2]))
            info["pools"].append({"pos": to_godot(m[:3, 3]), "size": [sx, sz], "color": col})
            continue
        if matname.startswith("Sky"):
            continue
        mesh_path = gmap.get(mguid)
        if not mesh_path or not mesh_path.endswith(".asset"):
            print("  건너뜀(메시 없음):", objs.get(go, {}).get("name"), mesh_path)
            continue
        p, n, c, idx = read_mesh(mesh_path)
        hp = np.c_[p, np.ones(len(p))] @ m.T
        wp = hp[:, :3]
        wp[:, 0] -= CENTER[0]
        wp[:, 2] = -(wp[:, 2] - CENTER[1])
        if n is not None:
            nm = np.linalg.inv(m[:3, :3]).T
            wn = n @ nm.T
            wn /= np.maximum(np.linalg.norm(wn, axis=1, keepdims=True), 1e-8)
            wn[:, 2] *= -1
        else:
            wn = np.tile([0, 1, 0], (len(p), 1)).astype(np.float32)
        col = c.astype(np.uint8) if c is not None else np.full((len(p), 4), 255, np.uint8)
        if col.shape[1] == 3:
            col = np.c_[col, np.full(len(p), 255, np.uint8)]
        tri = idx.reshape(-1, 3)[:, [0, 2, 1]]  # 거울 뒤집기로 감는 방향을 바꾼다
        P.append(wp.astype(np.float32)); N.append(wn.astype(np.float32)); C.append(col); I.append((tri + base).astype(np.uint32).ravel())
        base += len(p)

    for b in box:
        if not b["enabled"]:
            continue
        m, active = world(b["go"])
        if not active:
            continue
        center = (m @ np.r_[b["c"], 1])[:3]
        scale = np.linalg.norm(m[:3, :3], axis=0)
        info["colliders"].append({"name": objs.get(b["go"], {}).get("name"), "pos": to_godot(center), "quat": quat_from(m),
                                  "size": [abs(float(v)) for v in np.array(b["s"]) * scale]})
    for l in light:
        m, active = world(l["go"])
        if not active:
            continue
        fwd = m[:3, :3] @ np.array([0, 0, 1.0])
        info["lights"].append({"name": objs.get(l["go"], {}).get("name"), "type": l["type"], "pos": to_godot(m[:3, 3]),
                               "dir": [float(fwd[0]), float(fwd[1]), float(-fwd[2])], "color": l["color"],
                               "intensity": l["intensity"], "range": l["range"]})
    for go, o in objs.items():
        if o["name"].startswith("Spawn Point "):
            m, _ = world(go)
            info["spawns"].append(to_godot(m[:3, 3]))

    P = np.concatenate(P); N = np.concatenate(N); C = np.concatenate(C); I = np.concatenate(I)
    os.makedirs(out_dir, exist_ok=True)
    write_glb(os.path.join(out_dir, "env.glb"), P, N, C, I, scene_name)
    with open(os.path.join(out_dir, "env.json"), "w") as fh:
        json.dump(info, fh, ensure_ascii=False, indent=1)
    print(f"{scene_name}: 정점 {len(P):,} · 삼각형 {len(I)//3:,} · 충돌 {len(info['colliders'])} · 조명 {len(info['lights'])} · 웅덩이 {len(info['pools'])}")


def write_glb(path, P, N, C, I, name):
    # 32비트 인덱스 한 덩어리로 충분하다(정점색 재질 하나)
    bufs, views, accs = [], [], []
    off = 0
    def add(arr, target, comp, typ, normalized=False, minmax=False):
        nonlocal off
        b = arr.tobytes()
        pad = (-len(b)) % 4
        bufs.append(b + b"\0" * pad)
        views.append({"buffer": 0, "byteOffset": off, "byteLength": len(b), "target": target})
        acc = {"bufferView": len(views) - 1, "componentType": comp, "count": len(arr) if arr.ndim > 1 else arr.size, "type": typ}
        if normalized:
            acc["normalized"] = True
        if minmax:
            acc["min"] = arr.min(axis=0).tolist(); acc["max"] = arr.max(axis=0).tolist()
        accs.append(acc)
        off += len(b) + pad
        return len(accs) - 1
    ip = add(P, 34962, 5126, "VEC3", minmax=True)
    inn = add(N, 34962, 5126, "VEC3")
    ic = add(C, 34962, 5121, "VEC4", normalized=True)
    ii = add(I, 34963, 5125, "SCALAR")
    gltf = {
        "asset": {"version": "2.0", "generator": "zombie-edu unity_env_to_glb"},
        "scene": 0, "scenes": [{"nodes": [0]}],
        "nodes": [{"name": name, "mesh": 0}],
        "meshes": [{"name": name, "primitives": [{"attributes": {"POSITION": ip, "NORMAL": inn, "COLOR_0": ic}, "indices": ii, "material": 0}]}],
        "materials": [{"name": "vertexColor", "pbrMetallicRoughness": {"baseColorFactor": [1, 1, 1, 1], "metallicFactor": 0, "roughnessFactor": 0.9}}],
        "buffers": [{"byteLength": off}], "bufferViews": views, "accessors": accs,
    }
    js = json.dumps(gltf, separators=(",", ":")).encode()
    js += b" " * ((-len(js)) % 4)
    binb = b"".join(bufs)
    with open(path, "wb") as fh:
        fh.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(binb)))
        fh.write(struct.pack("<II", len(js), 0x4E4F534A)); fh.write(js)
        fh.write(struct.pack("<II", len(binb), 0x004E4942)); fh.write(binb)


if __name__ == "__main__":
    project, out = os.path.expanduser(sys.argv[1]), sys.argv[2]
    gmap = guid_map(os.path.join(project, "Assets"))
    for s in sys.argv[3:]:
        convert(project, os.path.join(out, s.lower()), s, gmap)
