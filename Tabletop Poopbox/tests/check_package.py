"""Checks assets, package structure and script wiring without requiring a Godot binary."""
import json,re,sys,wave,zipfile
from pathlib import Path
from PIL import Image
import numpy as np
root=Path(__file__).resolve().parents[1]; checks=0
def check(ok,msg):
    global checks
    if not ok: raise AssertionError(msg)
    checks+=1
data=json.loads((root/"assets/dice.json").read_text())
for side in [4,6,8,10,12,20,100]:
    die=data[str(side)]; points=np.array(die["vertices"]); faces=die["faces"]
    check(len(faces)==side,f"D{side} faces")
    for f in faces:
        ids=f["indices"]; n=np.array(f["normal"]); c=np.array(f["center"])
        check(len(ids)>=3 and len(set(ids))==len(ids) and all(0<=idx<len(points) for idx in ids),f"D{side} valid face indices")
        check(np.max(np.abs((points[ids]-c)@n))<1e-5,f"D{side} planar face")
        check(np.max((points-c)@n)<1e-5,f"D{side} convex hull")
    if side!=4:
        for i in range(side//2):
            check(np.dot(faces[i]["normal"],faces[-i-1]["normal"])<-.9999,f"D{side} opposite labels")
for p in (root/"assets").glob("*.jpg"):
    with Image.open(p) as im: im.verify(); check(im.width>=512,p.name)
for p in (root/"assets").glob("*.wav"):
    with wave.open(str(p)) as w: check(w.getnframes()>0 and w.getframerate()==44100,p.name)
for p in root.rglob("*.gd"):
    src=p.read_text()
    for ref in re.findall(r'res://([^"\s]+)',src):
        check((root/ref).exists(),f"{p.name}: {ref}")
    # Delimiter check outside of strings/comments (not a GDScript parser).
    stack=[]; in_string=None; skip=False; comment=False
    for ch in src:
        if comment:
            if ch=="\n": comment=False
            continue
        if in_string:
            if skip: skip=False
            elif ch=="\\": skip=True
            elif ch==in_string: in_string=None
            continue
        if ch=="#": comment=True
        elif ch in "'\"": in_string=ch
        elif ch in "([{": stack.append(ch)
        elif ch in ")]}":
            check(bool(stack) and stack.pop()=="([{"[")]}".index(ch)],f"{p.name} balanced delimiters")
    check(not stack and not in_string,p.name+" complete")
for p in (root/"examples").glob("*.ppbox"):
    doc=json.loads(p.read_text()); items=doc["objects"]
    check(doc["version"]==1 and doc["next_id"]>max(item["id"] for item in items),p.name)
    check(len(set(i["id"] for i in items))==len(items),p.name+" unique IDs")
    for item in items:
        check(len(item["position"])==3 and len(item["rotation"])==3,p.name+" transform")
print(f"PASS: {checks} static package checks (not a Godot runtime test)")
