"""Recover official historical *report-week* counts; never splice into the research input.
Keep raw flags, exact geography and source vintage, and reconcile against the workbook.
"""
import csv, datetime as dt, hashlib, io, json, pathlib, urllib.parse, urllib.request
from decimal import Decimal
from collections import Counter
from openpyxl import load_workbook
OUT=pathlib.Path("predictor-source-audit");OUT.mkdir(exist_ok=True)
CDC="https://data.cdc.gov/resource/x9gk-5huc.json"
def fetch(url):
    with urllib.request.urlopen(url,timeout=45) as r:
        b=r.read(20_000_001)
        if len(b)>20_000_000:raise RuntimeError("response too large")
        return b, r.headers.get("Last-Modified")
def query(where,select=None):
    q={"$where":where,"$limit":20000,"$order":"year, week, states"}
    if select:q["$select"]=select;q.pop("$order")
    b,modified=fetch(CDC+"?"+urllib.parse.urlencode(q))
    rows=json.loads(b)
    if len(rows)>=20000:raise RuntimeError("truncated response")
    return rows,hashlib.sha256(b).hexdigest(),modified
labels,_,_=query("year >= '2023' AND (lower(label) like '%mpox%' OR lower(label) like '%monkeypox%')","distinct label")
print("Exact source labels",labels,flush=True)
names={"NEW YORK CITY":"NewYorkCity","GEORGIA":"Georgia","ILLINOIS":"Illinois","NEW JERSEY":"NewJersey","COLORADO":"Colorado","MASSACHUSETTS":"Massachusetts","OHIO":"Ohio","NEW YORK (EXCLUDING NEW YORK CITY)":"NewYork","NEW YORK":"NewYork"}
rows,sha,modified=query("year between '2023' and '2026' AND (lower(label) like '%mpox%' OR lower(label) like '%monkeypox%')")
(OUT/"cdc_raw.json").write_text(json.dumps(rows))
print("CDC rows:",len(rows),"response sha256:",sha,"Last-Modified:",modified,flush=True)
print("Reporting areas:",sorted({r.get("states","") for r in rows}),flush=True)
print("Source years:",dict(Counter(r["year"] for r in rows)),flush=True)
print("NY geography labels:",sorted({(r.get("states",""),str(r.get("location1",""))) for r in rows if r.get("states","").upper().startswith("NEW YORK")}),flush=True)
# CDC MMWR week 1 contains Jan 4; Sunday starts the week.
def week_start(y,w):
    jan4=dt.date(y,1,4); first=jan4-dt.timedelta(days=(jan4.weekday()+1)%7)
    return first+dt.timedelta(weeks=w-1)
records=[]
for r in rows:
    j=names.get(r.get("states","").strip().upper())
    if not j:continue
    flag=r.get("m1_flag") or ""
    v=r.get("m1")
    count=None
    if v is not None and flag=="":
        n=Decimal(str(v))
        if not n.is_finite() or n<0 or n!=n.to_integral_value():raise ValueError("Invalid case count")
        count=int(n)
    elif flag=="-" and (v is None or Decimal(str(v))==0):
        count=0
    # Conflicting flag/count pairs are retained as unavailable, never forced to zero.
    records.append({"Jurisdiction":j,"date_week_start":str(week_start(int(r["year"]),int(r["week"]))),"Cases":count,"m1_raw":v,"m1_flag":flag,"label":r["label"],"source":"CDC NNDSS current report-week"})
keys=Counter((r["Jurisdiction"],r["date_week_start"]) for r in records)
if any(n>1 for n in keys.values()):raise RuntimeError("Ambiguous source keys: "+str([k for k,n in keys.items() if n>1][:10]))
if not records:raise RuntimeError("No recognized source records")
with (OUT/"cdc_report_week_candidate.csv").open("w") as f:
    w=csv.DictWriter(f,fieldnames=list(records[0]));w.writeheader();w.writerows(records)
wb=load_workbook("Paper/data_mpox.xlsx",read_only=True,data_only=True)
it=wb.active.values; cols=next(it); hist={}
for row in it:
    r=dict(zip(cols,row));j=r.get("Jurisdiction");d=r.get("date_week_start")
    if j in names.values() and d is not None:hist[j,str(d)[:10]]=r.get("Cases")
for j in dict.fromkeys(names.values()):
    x=[r for r in records if r["Jurisdiction"]==j]; valid=[r for r in x if r["Cases"] is not None]
    overlap=[r for r in valid if (j,r["date_week_start"]) in hist]
    print(json.dumps({"predictor":j,"rows":len(x),"first":min((r["date_week_start"] for r in valid),default=None),"last":max((r["date_week_start"] for r in valid),default=None),"year2023_valid":sum(r["date_week_start"].startswith("2023") for r in valid),"missing":len(x)-len(valid),"conflicting_no_case_flags":sum(r["m1_flag"]=="-" and r["Cases"] is None for r in x),"overlap":len(overlap),"equal":sum(r["Cases"]==hist[j,r["date_week_start"]] for r in overlap)}),flush=True)
print("Candidate report-week series only; no research input splicing or publication.")
