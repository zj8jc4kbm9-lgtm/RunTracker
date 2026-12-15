import json, urllib.request, pathlib
url="https://raw.githubusercontent.com/A-V29/NBA.Rosters/main/2026-27.NBA.Roster.json"
req=urllib.request.Request(url,headers={"User-Agent":"BasketChamps personal build"})
with urllib.request.urlopen(req,timeout=60) as f: data=json.load(f)
aliases={"BRK":"BKN","GS":"GSW","NO":"NOP","NY":"NYK","SA":"SAS","UTAH":"UTA","WSH":"WAS","PHO":"PHX"}
order="ATL BOS BKN CHA CHI CLE DAL DEN DET GSW HOU IND LAC LAL MEM MIA MIL MIN NOP NYK OKC ORL PHI PHX POR SAC SAS TOR UTA WAS".split()
mapping={}
for t in data.get("teams",[]):
 a=t.get("abbrev","");a=aliases.get(a,a)
 if a in order: mapping[t["tid"]]=order.index(a)
if len(mapping)!=30:
 raise ValueError(f"Expected 30 team IDs, got {mapping}")
rows=[]
def scale(x):return max(45,min(99,round(46+0.53*x)))
for p in data["players"]:
 if p.get("tid") not in mapping: continue
 ratings=p.get("ratings",[])
 if not ratings: continue
 r=ratings[-1]
 if isinstance(r,list):continue
 pos=p.get("pos",r.get("pos","SF"))
 role={"PG":0,"G":0,"SG":1,"GF":1,"G/F":1,"SF":2,"F":2,"PF":3,"FC":3,"F/C":3,"C":4}.get(pos,2)
 val=lambda k:r.get(k,50)
 ov=r.get("ovr",sum(val(k) for k in ["spd","fg","tp","diq","oiq","drb","pss","reb"])/8)
 age=2026-p.get("born",{}).get("year",2000)
 height=round(p.get("hgt",78)*2.54)
 rows.append(dict(team=mapping[p["tid"]],name=p.get("name") or (p.get("firstName","")+" "+p.get("lastName","")).strip(),age=max(18,age),role=role,height=height,rating=scale(ov),potential=max(scale(ov),scale(r.get("pot",ov+(8 if age<24 else 0)))),contract=max(1,p.get("contract",{}).get("exp",2027)-2026),shooting=scale(val("fg")),three=scale(val("tp")),speed=scale(val("spd")),defense=scale(val("diq")),passing=scale(val("pss")),rebound=scale(val("reb"))))
assert len(rows)>=400, len(rows)
assert all(sum(r["team"]==t for r in rows)>=10 for t in range(30))
pathlib.Path("Sources/rosters.json").write_text(json.dumps(rows,ensure_ascii=False))
print("Imported",len(rows),"players across 30 teams")
