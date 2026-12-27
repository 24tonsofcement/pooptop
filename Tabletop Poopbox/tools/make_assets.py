"""Generate original seamless textures, interaction sounds and labeled die geometry."""
from pathlib import Path
import math, json, wave
import numpy as np
from PIL import Image
from scipy.spatial import ConvexHull, HalfspaceIntersection
ROOT=Path(__file__).resolve().parents[1]/"assets"
ROOT.mkdir(exist_ok=True)
rng=np.random.default_rng(7423)
n=1024
y,x=np.mgrid[0:n,0:n]/n
grain=np.sin(2*np.pi*(x*25+0.9*np.sin(y*2*np.pi)+0.4*np.sin(y*6*np.pi)))
grain+=0.28*np.sin(2*np.pi*(x*91+0.8*np.sin(y*4*np.pi)))
planks=(np.floor(x*7)%7)
variation=np.array([-5,5,-12,8,-2,5,-7])[planks.astype(int)]
seams=np.exp(-((np.sin(x*7*np.pi))/.018)**2)
v=grain*8+variation+3*rng.normal(size=(n,n))-18*seams
base=np.array([112,72,43])
Image.fromarray(np.uint8(np.clip(base+v[...,None],0,255))).save(ROOT/"walnut.jpg",quality=92)
felt=(rng.normal(0,4,(512,512))+2*np.sin(np.mgrid[0:512,0:512][0]*2.7))
Image.fromarray(np.uint8(np.clip(np.array([37,77,64])+felt[...,None],0,255))).save(ROOT/"felt.jpg",quality=93)
for name,length,freq in [("pick",.10,340),("drop",.18,105),("roll",.30,180),("notify",.22,650)]:
    t=np.arange(int(44100*length))/44100
    sig=(np.sin(2*np.pi*freq*t*np.exp(-t*3))*.22+rng.normal(0,.1,len(t)))*np.exp(-t*30)
    sig*=np.minimum(t/.003,1)
    with wave.open(str(ROOT/(name+".wav")),"wb") as w:
        w.setparams((1,2,44100,0,"NONE","not compressed"))
        w.writeframes((sig*32767).astype("<i2").tobytes())
phi=(1+math.sqrt(5))/2
tet=[(1,1,1),(-1,-1,1),(-1,1,-1),(1,-1,-1)]
cube=[(a,b,c) for a in [-1,1] for b in [-1,1] for c in [-1,1]]
octa=[tuple(np.eye(3)[i]*s) for i in range(3) for s in [-1,1]]
ico=[(0,a,b*phi) for a in [-1,1] for b in [-1,1]]+[(b*phi,0,a) for a in [-1,1] for b in [-1,1]]+[(a,b*phi,0) for a in [-1,1] for b in [-1,1]]
dode=cube+[(0,a/phi,b*phi) for a in [-1,1] for b in [-1,1]]+[(b*phi,0,a/phi) for a in [-1,1] for b in [-1,1]]+[(a/phi,b*phi,0) for a in [-1,1] for b in [-1,1]]
# Dual of a regular pentagonal antiprism, yielding ten quadrilateral faces.
anti=np.array([(math.cos(2*math.pi*i/5+offset),h,math.sin(2*math.pi*i/5+offset)) for h,offset in [(0.55,0),(-0.55,math.pi/5)] for i in range(5)])
ah=ConvexHull(anti)
dual=[]
for eq in ah.equations:
    p=eq[:3]/-eq[3]
    if not any(np.linalg.norm(p-q)<1e-5 for q in dual): dual.append(p)
# 100 supporting planes with approximately uniform spherical normals in opposite pairs.
# Their intersection is a convex, near-spherical die with 100 distinct faces.
normals=[]
for i in range(50):
    y=(i+.5)/50
    angle=i*math.pi*(3-math.sqrt(5))
    r=math.sqrt(1-y*y)
    n=np.array([r*math.cos(angle),y,r*math.sin(angle)])
    normals.extend([n,-n])
halfspaces=np.column_stack([np.array(normals),-np.ones(100)])
hundred=HalfspaceIntersection(halfspaces,np.zeros(3)).intersections
out={}
for count,raw in [(4,tet),(6,cube),(8,octa),(10,dual),(12,dode),(20,ico),(100,hundred)]:
    pts=np.array(raw,dtype=float); pts/=np.max(np.linalg.norm(pts,axis=1)); pts*=.50 if count==100 else .36
    hull=ConvexHull(pts); faces=[]
    for eq in hull.equations:
        normal=eq[:3]
        if any(np.linalg.norm(normal-np.array(f["normal"]))<1e-5 for f in faces): continue
        inds=np.where(np.abs(pts@normal+eq[3])<1e-6)[0]
        center=pts[inds].mean(axis=0)
        right=pts[inds[0]]-center; right/=np.linalg.norm(right)
        up=np.cross(normal,right)
        inds=sorted(inds,key=lambda i:math.atan2(np.dot(pts[i]-center,up),np.dot(pts[i]-center,right)))
        faces.append(dict(indices=[int(i) for i in inds],normal=normal.tolist(),center=center.tolist()))
    assert len(faces)==count,(count,len(faces))
    if count > 4:
        # Keep opposite faces paired (D6 opposite numbers sum to seven, etc.).
        ordered=[None]*count; remaining=list(faces)
        for i in range(count//2):
            f=remaining.pop(0)
            j=min(range(len(remaining)), key=lambda j: np.dot(f["normal"],remaining[j]["normal"]))
            opposite=remaining.pop(j)
            ordered[i]=f
            ordered[-1-i]=opposite
        faces=ordered
    out[str(count)]=dict(vertices=pts.tolist(),faces=faces)
(ROOT/"dice.json").write_text(json.dumps(out,separators=(",",":")))
