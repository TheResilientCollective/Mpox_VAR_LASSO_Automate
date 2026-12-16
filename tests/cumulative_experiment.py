"""Paired cumulative-count experiment using the already archived data vintage.
Two pre-specified, causal-in-week-order proxies, neither is onset incidence:
positive increments (ignore downward corrections in the count proxy) and
revision debt (offset subsequent increases against outstanding corrections).
No m4, no future rows, no smoothing, no Philadelphia, no source refetch.
"""
import csv, json, pathlib, hashlib, datetime as dt
from collections import defaultdict
from cdc_mpox_shadow import transform
SRC=pathlib.Path("locked-operational-data")
OUT=pathlib.Path("cumulative-experiment");OUT.mkdir(exist_ok=True)
EXPECTED="e177eff0b8eeeb1a86ea09220af2e83b7a7f753814f4600bd6d7138392c0c960"
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def read(p):
    with p.open(newline="") as f:return list(csv.DictReader(f))
m=json.loads((SRC/"manifest.json").read_text())
assert sha(SRC/"panel.csv")==m["panel_sha256"]==EXPECTED
assert sha(SRC/"cdc_raw.csv")==m["source_cdc"]["sha256"]
assert sha(SRC/"local_source.csv")==m["source_local"]["sha256"]
assert m["training_weeks"]==100 and m["rows"]==1000 and "Philadelphia" not in m["cohort"]
original=read(SRC/"panel.csv")
local={"LA","SanDiego"}
rows=transform(read(SRC/"cdc_raw.csv"))
by=defaultdict(list)
for r in rows:
    if r["product"]=="current_year_ytd" and r["jurisdiction"] in m["cohort"]:
        by[r["jurisdiction"],r["reference_year"]].append(r)
def proxies(delta,debt):
    if delta<0:return 0,0,debt-delta
    offset=min(delta,debt)
    return delta,delta-offset,debt-offset
assert proxies(-3,0)==(0,0,3) and proxies(2,3)==(2,0,1) and proxies(4,1)==(4,3,0)
selected={};audit=[]
for (j,y),group in sorted(by.items()):
    if y not in (2025,2026):continue
    debt=0;running=0;prev=0;expected=1;sum_pos=0;sum_debt=0;neg=0
    for r in sorted(group,key=lambda x:x["mmwr_week"]):
        d=r["date_week_start"]
        if d>m["origin"]:break
        if r["mmwr_week"]!=expected or r["value"] is None:
            raise ValueError(f"Missing cumulative observation {j} {y} week {expected}; refuse imputation")
        expected+=1
        v=r["value"];delta=v-prev;prev=v
        assert r["net_weekly_change"]==delta
        pos,adj,debt=proxies(delta,debt)
        sum_pos+=pos;sum_debt+=adj;running+=delta;neg+=min(delta,0)
        assert sum_debt-debt==running==v
        selected[j,d]=(pos,adj)
        audit.append(dict(jurisdiction=j,year=y,week=r["mmwr_week"],date=d,ytd=v,signed_delta=delta,positive_increment=pos,debt_adjusted_increment=adj,outstanding_debt=debt))
    print(f"{j} {y}: cumulative={running} positive={sum_pos} debt_adjusted={sum_debt} negative_corrections={neg} outstanding_debt={debt}")
for i,name in enumerate(("positive_increment","debt_adjusted")):
    p=OUT/(name+".csv")
    with p.open("w",newline="") as f:
        w=csv.DictWriter(f,fieldnames=["Jurisdiction","date_week_start","Cases"]);w.writeheader()
        for r in original:
            j,d=r["Jurisdiction"],r["date_week_start"]
            w.writerow(dict(r,Cases=r["Cases"] if j in local else selected[j,d][i]))
    assert len(read(p))==1000
with (OUT/"revision_ledger.csv").open("w",newline="") as f:
    w=csv.DictWriter(f,fieldnames=list(audit[0]));w.writeheader();w.writerows(audit)
(OUT/"manifest.json").write_text(json.dumps(dict(publishable=False,source_run=49593779451,baseline_sha256=EXPECTED,cohort=m["cohort"],start=m["start"],origin=m["origin"],target=m["target"],positive_sha256=sha(OUT/"positive_increment.csv"),debt_sha256=sha(OUT/"debt_adjusted.csv"),ledger_sha256=sha(OUT/"revision_ledger.csv"),limitations="Retrospective snapshot, not as-issued; increments measure surveillance net changes not incidence; debt resets at MMWR year boundary; no backward redistribution."),indent=2))
print("Verified paired 100-week panels and signed revision ledger. No publication.")
