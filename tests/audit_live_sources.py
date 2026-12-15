"""Read-only public endpoint audit. Print coverage/provenance, not raw rows."""
import csv
import datetime as dt
import hashlib
import io
import json
import urllib.request
from collections import defaultdict

BASE = "https://oss.resilientservice.mooo.com/resilentpublic/"
SOURCES = {
    "cdc_raw": "pathogens/cdc/nndss/raw/mpox/mpox_raw.csv",
    "cdc_processed": "latest/pathogens/mpox/usa/mpox_usa_weekly_basic.csv",
    "sd": "latest/pathogens/mpox/california/mpox_sd_weekly_basic.csv",
    "la": "latest/pathogens/mpox/california/mpox_la_weekly_basic.csv",
    "sf": "latest/pathogens/mpox/california/mpox_sf_weekly_basic.csv",
    "aggregated": "latest/pathogens/mpox/aggregated/mpox_aggregated.csv",
    "published_forecasts": "latest/pathogens/mpox/forecast/mpox_case_reports.csv",
}
REQUIRED = {"SanDiego","LA","Philadelphia","Illinois","Colorado","Ohio",
            "Georgia","NewYorkCity","NewJersey","NewYork","Massachusetts"}
ALIASES = {"LosAngelesCounty":"LA","Los Angeles County":"LA","San Diego":"SanDiego",
           "San Diego County":"SanDiego"}
def audit(name, path):
    req=urllib.request.Request(BASE+path,headers={"User-Agent":"ResilientShield-staging-audit/1"})
    with urllib.request.urlopen(req, timeout=40) as response:
        raw=response.read(30_000_001)
        if len(raw)>30_000_000: raise ValueError("source too large")
        meta={"source":name,"sha256":hashlib.sha256(raw).hexdigest(),
              "bytes":len(raw),"last_modified":response.headers.get("Last-Modified")}
    rows=csv.DictReader(io.StringIO(raw.decode("utf-8-sig")))
    if not rows.fieldnames: raise ValueError("empty CSV")
    meta["columns"]=rows.fieldnames
    counts=defaultdict(list)
    total=0
    for row in rows:
        total+=1
        if row.get("type")=="forecast": continue
        j=row.get("Jurisdiction") or row.get("jurisdiction") or row.get("location1")
        date=row.get("date_week_start") or row.get("epiweek_start")
        if not j or not date: continue
        j=ALIASES.get(j,j)
        try: day=dt.date.fromisoformat(date[:10])
        except ValueError: continue
        v=row.get("Cases",row.get("cases",""))
        try: valid=float(v)>=0 and float(v).is_integer()
        except (TypeError,ValueError): valid=False
        counts[j].append((day,valid))
    meta["rows"]=total
    meta["required_coverage"]={}
    for j in sorted(REQUIRED):
        obs=counts.get(j,[])
        if not obs: continue
        dates=sorted({date for date,_ in obs})
        meta["required_coverage"][j]={"first":str(dates[0]),"last":str(dates[-1]),
            "rows":len(obs),"duplicates":len(obs)-len(dates),
            "invalid_or_missing":sum(not valid for _,valid in obs),
            "non_sundays":sum(d.weekday()!=6 for d in dates),
            "missing_calendar_weeks":(dates[-1]-dates[0]).days//7+1-len(dates)}
    if name=="aggregated":
        meta["missing_required"]=sorted(REQUIRED-set(counts))
    print(json.dumps(meta,sort_keys=True),flush=True)
    return name!="aggregated" or not meta.get("missing_required")
ok=True
for name,path in SOURCES.items():
    try:
        if not audit(name,path): ok=False
    except Exception as e:
        print(json.dumps({"source":name,"error":str(e)}),flush=True)
        if name=="aggregated": ok=False
if not ok: raise SystemExit("Operational aggregate unavailable or required series missing")
