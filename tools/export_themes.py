#!/usr/bin/env python3
"""zombie-edu의 테마 정보(괴물, 플레이어 의상, 손에 드는 아이템)를 모아 data/themes.json을 만들고 GLB를 복사한다.

각 배경 장면의 EnvironmentInfo → 괴물 프리팹(ZombieLook 값), 의상 프리팹, 원거리·회복 아이템 프리팹을 따라간다.
GLB 원본은 SourceModels/<Monsters|Items|Players>에 있다(놀이터 = neighborhood 장면).
사용: python3 tools/export_themes.py ~/zombie-edu .
"""
import json
import os
import re
import shutil
import sys

sys.path.insert(0, os.path.dirname(__file__))
from unity_env_to_glb import guid_map  # noqa: E402

SCENES = ["Graveyard", "Campground", "Snow", "Desert", "Space", "Neighborhood"]
NAMES = {"graveyard": "묘지", "campground": "숲속 캠핑장", "snow": "눈 내리는 마을", "desert": "사막 마을", "space": "우주 기지", "neighborhood": "동네 놀이터"}
SOURCE_DIR = {"neighborhood": "playground"}


def unescape(s):
    s = s.strip()
    if s.startswith('"'):
        s = re.sub(r"\\x([0-9A-Fa-f]{2})", r"\\u00\1", s)
        return json.loads(s)
    return s


def mono_fields(path, keys):
    t = open(path).read()
    out = {}
    for k in keys:
        m = re.search(r"^(\s+)" + k + r": (.*)$", t, re.M)
        if m:
            v = m.group(2)
            if v.startswith('"'):
                # 따옴표 문자열은 여러 줄에 걸칠 수 있다(줄바꿈은 공백 하나로 접힌다)
                rest = t[m.end():].split("\n")
                i = 0
                while not re.search(r'(?<!\\)"\s*$', v) or v == '"':
                    v += " " + rest[i].strip()
                    i += 1
            out[k] = unescape(v)
    return out


def main():
    project, dest = os.path.expanduser(sys.argv[1]), sys.argv[2]
    gmap = guid_map(os.path.join(project, "Assets"))
    src = os.path.join(project, "SourceModels")
    themes = {}
    for scene in SCENES:
        key = scene.lower()
        sd = SOURCE_DIR.get(key, key)
        t = open(os.path.join(project, "Assets/Scenes/Environments", scene + ".unity")).read()
        block = t[t.index("monsters:"):]
        mons = re.findall(r"guid: (\w+)", block.split("includeOriginalZombie")[0])
        def one(field):
            m = re.search(field + r": \{fileID: -?\d+, guid: (\w+)", block.replace("\n    ", " "))
            return gmap.get(m.group(1)) if m else None
        info = {"name": NAMES[key], "monsters": []}
        for g in mons:
            prefab = gmap[g]
            f = mono_fields(prefab, ["displayName", "hint", "firstWave", "hits", "damage", "speedFactor", "labelHeight",
                                     "moveClip", "idleClip", "attackClip", "hitClip", "deathClip", "animationSpeed"])
            file = os.path.basename(prefab)[:-7]
            glb = os.path.join(src, "Monsters", sd, file + ".glb")
            os.makedirs(os.path.join(dest, "assets/monsters", key), exist_ok=True)
            shutil.copy(glb, os.path.join(dest, "assets/monsters", key, file + ".glb"))
            info["monsters"].append({
                "file": f"res://assets/monsters/{key}/{file}.glb", "name": f.get("displayName", file), "hint": f.get("hint", ""),
                "wave": int(f.get("firstWave", 1)), "hits": int(f.get("hits", 1)), "damage": float(f.get("damage", 6)),
                "speed": float(f.get("speedFactor", 1)), "label": float(f.get("labelHeight", 2.2)), "anim": float(f.get("animationSpeed", 0.5)),
                "move": f.get("moveClip") or "move", "idle": f.get("idleClip") or "idle", "attack": f.get("attackClip") or "",
                "hit": f.get("hitClip") or "hit", "death": f.get("deathClip") or "death",
            })
        outfit = one("playerOutfit")
        name = os.path.basename(outfit)[:-7]
        os.makedirs(os.path.join(dest, "assets/players"), exist_ok=True)
        shutil.copy(os.path.join(src, "Players", name + ".glb"), os.path.join(dest, "assets/players", name + ".glb"))
        info["player"] = f"res://assets/players/{name}.glb"
        for slot in ["rangedItem", "healItem"]:
            p = one(slot)
            if not p:
                continue
            f = mono_fields(p, ["label", "kind", "holdClip", "useClip", "moveClip"])
            file = os.path.basename(p)[:-7]
            os.makedirs(os.path.join(dest, "assets/items", key), exist_ok=True)
            shutil.copy(os.path.join(src, "Items", sd, file + ".glb"), os.path.join(dest, "assets/items", key, file + ".glb"))
            info["ranged" if slot == "rangedItem" else "heal"] = {
                "file": f"res://assets/items/{key}/{file}.glb", "label": f.get("label", ""), "hold": f.get("holdClip", "idle"),
                "use": f.get("useClip", ""), "move": f.get("moveClip", "walk"),
            }
        themes[key] = info
        print(key, info["player"].split("/")[-1], [m["name"] for m in info["monsters"]], info.get("ranged", {}).get("label"))
    with open(os.path.join(dest, "data/themes.json"), "w") as fh:
        json.dump(themes, fh, ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
