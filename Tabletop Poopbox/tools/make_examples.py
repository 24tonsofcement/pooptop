from pathlib import Path
import json,itertools,random
root=Path(__file__).resolve().parents[1]/"examples"
root.mkdir(exist_ok=True)
def write(name,items):
    doc={"version":1,"objects":items,"assets":{},"annotations":[],"next_id":len(items)+1,"next_group":1}
    (root/(name+".ppbox")).write_text(json.dumps(doc,ensure_ascii=False,indent=2))
def item(i,kind,x,y,z,color,data=None,lock=False):
    return {"id":i,"kind":kind,"title":kind.upper() if kind[0]=="d" and kind[1:].isdigit() else kind.capitalize(),"data":data or {},"color":color,"position":[x,y,z],"rotation":[0,0,0],"velocity":[0,0,0],"angular":[0,0,0],"mass":0.3,"locked":lock,"group":0,"hand":-1,"held":0}
# A sandbox token exercise rather than a fully rules-enforced checker board.
items=[item(1,"board",0,1.22,0,"#d4c8ae",lock=True)]
for row,color in [(-.8,"#d9b677"),(.8,"#333c41")]:
    for x in [-1.2,-.4,.4,1.2]:
        items.append(item(len(items)+1,"token",x,1.34,row,color))
write("Token practice",items)
cards=[{"rank":rank,"suit":suit,"face_down":True} for rank,suit in itertools.product(["A","2","3","4","5","6","7","8","9","10","J","Q","K"],["♠","♥","♦","♣"])]
random.Random(8).shuffle(cards)
items=[item(1,"deck",-2,1.53,0,"#ddc6a3",{"cards":cards,"count":52})]
for i,sides in enumerate([4,6,8,10,12,20]):
    items.append(item(len(items)+1,"d"+str(sides),-.85+(i%3)*.95,1.63,-.7+(i//3)*.95,["#ddbc7c","#537f91","#ce827b","#a9b48c","#76638e","#dfdec8"][i]))
items.append(item(len(items)+1,"button",2,1.35,0,"#799a7b",{"label":"ROLL","script":"roll\nmessage Dice rolled"}))
items.append(item(len(items)+1,"counter",3,1.27,0,"#9ab5bd",{"value":0}))
items.append(item(len(items)+1,"bag",3,1.67,-1.3,"#a18b6e",{"contents":[],"count":0}))
write("Cards and dice",items)
