"""Freeze the approved ten-series reported-count panel. No imputation.
The historical research workbook remains unchanged. Archive raw bytes, selected
rows, source hashes and exact dates; no dependence on Philadelphia or CDPH.
"""
import csv,datetime as dt,io,json,pathlib,urllib.request,hashlib
from zoneinfo import ZoneInfo
from cdc_mpox_shadow import transform,URL
OUT=pathlib.Path("locked-operational-data");OUT.mkdir(exist_ok=True)
AGG="https://oss.resilientservice.mooo.com/resilentpublic/latest/pathogens/mpox/aggregated/mpox_aggregated.csv"
COHORT=("NewYorkCity","LA","Georgia","Illinois","NewJersey","SanDiego","Colorado","Massachusetts","Ohio","NewYork")
START=dt.date(2024,12,29)
asof=dt.datetime.now(ZoneInfo("America/Los_Angeles"))
issue=asof.date()-dt.timedelta(days=(asof.weekday()+1)%7)
def fetch(url,name):
    with urllib.request.urlopen(url,timeout=60) as r:
        raw=r.read(40_000_001);modified=r.headers.get("Last-Modified")
    if len(raw)>40_000_000:raise ValueError("oversize")
    (OUT/name).write_bytes(raw)
    return list(csv.DictReader(io.StringIO(raw.decode("utf-8-sig")))),dict(url=url,sha256=hashlib.sha256(raw).hexdigest(),last_modified=modified)
raw,cdc=fetch(URL,"cdc_raw.csv")
agg,local=fetch(AGG,"local_source.csv")
data={}
def add(j,d,v):
    if d.weekday()!=6:raise ValueError("Non-Sunday")
    if (j,d) in data:raise ValueError("Duplicate")
    data[j,d]=v
for r in transform(raw):
    if r["product"]=="reported_week" and r["jurisdiction"] in COHORT:
        add(r["jurisdiction"],dt.date.fromisoformat(r["date_week_start"]),r["value"])
for r in agg:
    j=r["Jurisdiction"]
    if j in ("LosAngelesCounty","Los Angeles County"):j="LA"
    if j not in ("LA","SanDiego"):continue
    x=r["Cases"];v=float(x) if x not in ("","NA","NaN") else None
    if v is not None and (v<0 or not v.is_integer()):raise ValueError("Invalid local count")
    add(j,dt.date.fromisoformat(r["date_week_start"][:10]),None if v is None else int(v))
latest={j:max(d for (k,d),v in data.items() if k==j and v is not None and d<issue) for j in COHORT}
end=min(latest.values())
dates=[START+dt.timedelta(weeks=i) for i in range((end-START).days//7+1)]
assert len(dates)>=52
missing=[(j,str(d)) for d in dates for j in COHORT if data.get((j,d)) is None]
if missing:raise ValueError("Fixed training window incomplete: "+str(missing))
def write(name,rows):
    p=OUT/name
    with p.open("w") as f:
        w=csv.writer(f);w.writerow(["Jurisdiction","date_week_start","Cases"]);w.writerows(rows)
    return hashlib.sha256(p.read_bytes()).hexdigest()
panel_hash=write("panel.csv",[(j,str(d),data[j,d]) for d in dates for j in COHORT])
sd_hash=write("sd.csv",[(j,str(d),v) for (j,d),v in sorted(data.items()) if j=="SanDiego" and d<issue and v is not None])
target=end+dt.timedelta(days=14)
meta=dict(publishable=False,source_cdc=cdc,source_local=local,cohort=list(COHORT),panel_sha256=panel_hash,sd_sha256=sd_hash,as_of=asof.isoformat(),issue_week=str(issue),start=str(START),origin=str(end),target=str(target),training_weeks=len(dates),rows=len(dates)*len(COHORT),latest={j:str(d) for j,d in latest.items()},target_status="future_week" if target>issue and target>latest["SanDiego"] else "current_week" if target==issue and target>latest["SanDiego"] else "past_or_observed",semantics="CDC m1 reported weekly counts and existing county counts; distinct from revised cumulative product",evaluation="current snapshot, not historic as-issued vintages")
(OUT/"manifest.json").write_text(json.dumps(meta,indent=2))
print(json.dumps(meta))
