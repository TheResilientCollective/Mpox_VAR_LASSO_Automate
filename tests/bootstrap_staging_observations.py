"""Independent public-data bootstrap. Only writes a local staging manifest."""
import csv, datetime as dt, io, json, hashlib, urllib.request, os
from zoneinfo import ZoneInfo
from collections import defaultdict
from pathlib import Path
BASE="https://oss.resilientservice.mooo.com/resilentpublic/latest/pathogens/mpox/"
def fetch(path):
    with urllib.request.urlopen(BASE+path,timeout=30) as r:
        raw=r.read(10_000_001)
        assert len(raw)<=10_000_000
    return list(csv.DictReader(io.StringIO(raw.decode("utf-8-sig")))),hashlib.sha256(raw).hexdigest()
local,sd_sha=fetch("california/mpox_sd_weekly_basic.csv")
agg,agg_sha=fetch("aggregated/mpox_aggregated.csv")
today=dt.datetime.now(ZoneInfo("America/Los_Angeles")).date()
issue=today-dt.timedelta(days=(today.weekday()+1)%7)
obs=[]
for r in local:
    if r["Jurisdiction"]!="SanDiego": continue
    date=dt.date.fromisoformat(r["date_week_start"])
    if date>=issue: continue
    x=float(r["Cases"])
    assert x.is_integer() and x>=0
    obs.append((date,int(x)))
obs.sort()
assert len(obs)>52 and all((b[0]-a[0]).days==7 for a,b in zip(obs,obs[1:]))
origin=obs[-1][0]
target=origin+dt.timedelta(days=14)
coverage=defaultdict(set)
aliases={"LosAngelesCounty":"LA","Los Angeles County":"LA"}
for r in agg:
    coverage[aliases.get(r["Jurisdiction"],r["Jurisdiction"])].add(r["date_week_start"])
required=["SanDiego","LA","Philadelphia","Illinois","Colorado","Ohio","Georgia","NewYorkCity","NewJersey","NewYork","Massachusetts"]
models=[]
if target>=issue and (today-origin).days<=20:
    models=[{"method":"NAIVE","variant":"independent_persistence","status":"experimental",
       "predicted":obs[-1][1],"origin":str(origin),"target":str(target),
       "reason":"Independent raw-count persistence; R model execution not verified."}]
for m in ["VAR_LASSO","AR_LASSO","NB_AR_LASSO","ARIMA"]:
    models.append({"method":m,"status":"withheld","reason":"Awaiting verified R execution."})
d={"schema_version":1,"stage":"staging","publishable":False,"status":"observations_only",
   "reference_status":"withheld","reason":"Philadelphia is missing from the aggregate; reference model not verified.",
   "as_of":str(today),"run_id":os.environ.get("GITHUB_RUN_ID"),"commit":os.environ.get("GITHUB_SHA"),
   "origin":str(origin),"target":str(target),"target_relation":"future_week" if target>today else "current_week" if target>=issue else "past_week",
   "source_sha256":{"sd":sd_sha,"aggregate":agg_sha},
   "observations":[{"date":str(date),"cases":cases} for date,cases in obs[-16:]],
   "models":models,"coverage":[{"jurisdiction":j,"latest":max(coverage[j],default=None),"first":min(coverage[j],default=None),"rows":len(coverage[j])} for j in required],
   "limitations":["Independent public-data bootstrap, not a verified five-model run.",
     "The naive estimate is a raw-count persistence calculation, not a validated current forecast.",
     "No production publication."]}
Path("staging-output").mkdir(exist_ok=True)
Path("staging-output/status.json").write_text(json.dumps(d,indent=2)+"\n")
print(json.dumps({"origin":str(origin),"target":str(target),"latest_cases":obs[-1][1],
  "observations":len(obs),"missing":[j for j in required if not coverage[j]],"persistence":models[0]}))
