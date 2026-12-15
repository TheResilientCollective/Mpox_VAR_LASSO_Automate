"""Independent horizon, source and baseline audit. No public writes.
A forecast's horizon is counted from its own jurisdiction's last observed epiweek.
Latest-revised backtests are explicitly not as-issued performance."""
import csv, datetime as dt, hashlib, io, json, math, pathlib, statistics, urllib.request
from collections import defaultdict
from zoneinfo import ZoneInfo
BASE="https://oss.resilientservice.mooo.com/resilentpublic/"
OUT=pathlib.Path("regional-horizon-audit")
OUT.mkdir(exist_ok=True)
TODAY=dt.datetime.now(ZoneInfo("America/Los_Angeles")).date()
ISSUE=TODAY-dt.timedelta(days=(TODAY.weekday()+1)%7)
DAY=dt.timedelta(days=7)
ALIASES={"LosAngelesCounty":"LA","Los Angeles County":"LA","San Diego":"SanDiego","San Diego County":"SanDiego","New York City":"NewYorkCity","Washington State":"Washington"}
DISPLAY=["SanDiego","LA","Washington","Texas","Illinois","Florida","Georgia","NewYorkCity"]
def load(key,path):
    with urllib.request.urlopen(BASE+path,timeout=45) as r:
        raw=r.read()
        meta={"path":path,"sha256":hashlib.sha256(raw).hexdigest(),"last_modified":r.headers.get("Last-Modified")}
    (OUT/(key+".csv")).write_bytes(raw)
    return list(csv.DictReader(io.StringIO(raw.decode("utf-8-sig")))),meta
def parse(rows):
    groups=defaultdict(dict)
    for r in rows:
        j=ALIASES.get(r["Jurisdiction"],r["Jurisdiction"])
        d=dt.date.fromisoformat(r["date_week_start"])
        if d.weekday()!=6 or d in groups[j]: raise ValueError(f"Bad or duplicate epiweek: {j} {d}")
        s=r["Cases"].strip()
        v=None if s in {"","NA","NaN"} else float(s)
        if v is not None and (not math.isfinite(v) or v<0 or v!=int(v)): raise ValueError(f"Invalid count: {j} {d}")
        groups[j][d]=None if v is None else int(v)
    return groups
def history(series,cutoff):
    valid={d:v for d,v in series.items() if d<cutoff and v is not None}
    if not valid:return []
    d=max(valid); tail=[]
    while d in valid:
        tail.append((d,valid[d]));d-=DAY
    return list(reversed(tail))
def predict(tail):
    if len(tail)<4:return {}
    return {"PERSISTENCE":tail[-1][1],"MEAN4":statistics.mean(v for _,v in tail[-4:])}
def audit(j,series):
    tail=history(series,ISSUE)
    info={"jurisdiction":j,"completed_nonmissing_weeks":sum(d<ISSUE and v is not None for d,v in series.items()),"contiguous_weeks":len(tail),"forecast_horizons":[]}
    if not tail:return info
    origin=tail[-1][0]
    info.update(origin=str(origin),last_observed=tail[-1][1],age_days=(TODAY-origin).days)
    for h in (1,2):
        target=origin+h*DAY
        relation="future_week" if target> TODAY else "current_week" if target>=ISSUE else "past_week"
        eligible=relation!="past_week" and (TODAY-origin).days<=20 and len(tail)>=4 and series.get(target) is None
        row={"horizon_weeks":h,"target":str(target),"relation":relation,"eligible_current_estimate":eligible,"eligible_future_forecast":eligible and relation=="future_week","baselines":predict(tail) if eligible else {},"retrospective":{}}
        # Identical evaluation origins for both models at each horizon.
        scores=defaultdict(list)
        for i in range(max(3,len(tail)-54),len(tail)-h):
            actual=tail[i+h][1]
            for method,value in predict(tail[:i+1]).items():
                scores[method].append((value,actual,tail[i][1]))
        for m,values in scores.items():
            errors=[a-b for a,b,_ in values]
            ups=[abs(a-b) for a,b,c in values if b>c]
            row["retrospective"][m]={"n":len(errors),"mae":statistics.mean(map(abs,errors)),"rmse":math.sqrt(statistics.mean(e*e for e in errors)),"bias":statistics.mean(errors),"upward_mae":statistics.mean(ups) if ups else None}
        info["forecast_horizons"].append(row)
    return info
def compare(a,b):
    dates=[d for d in a.keys()&b.keys() if a[d] is not None and b[d] is not None]
    diff=[a[d]-b[d] for d in dates]
    return {"overlap":len(diff),"exact":sum(x==0 for x in diff),"mae":statistics.mean(map(abs,diff)) if diff else None}
# Tests: a true zero remains an observation; a gap ends the contiguous tail;
# an unrelated region cannot affect either target; target week's count cannot leak.
fixture={dt.date(2026,11,1):4,dt.date(2026,11,8):0,dt.date(2026,11,15):None,dt.date(2026,11,22):8}
assert history(fixture,dt.date(2026,11,15))[-1][1]==0
assert history(fixture,dt.date(2026,11,29))==[(dt.date(2026,11,22),8)]
assert history(fixture,dt.date(2026,11,22))[-1][0]==dt.date(2026,11,8)
agg,ma=load("aggregate","latest/pathogens/mpox/aggregated/mpox_aggregated.csv")
local,ms=load("sd","latest/pathogens/mpox/california/mpox_sd_weekly_basic.csv")
cdc,mc=load("cdc_processed","pathogens/cdc/nndss/diseases/mpox/mpox_combined_basic.csv")
groups=parse(agg); sd=parse(local); national=parse(cdc)
# The local county and aggregate must agree at shared dates before using SD.
sd_compare=compare(groups.get("SanDiego",{}),sd.get("SanDiego",{}))
assert sd_compare["overlap"]>52 and sd_compare["exact"]==sd_compare["overlap"]
results=[audit(j,groups.get(j,{})) for j in sorted(set(groups)|set(DISPLAY))]
for r in results:
    j=r["jurisdiction"]
    r["aggregate_vs_cdc_processed"]=compare(groups.get(j,{}),national.get(j,{}))
manifest={"publishable":False,"as_of":str(TODAY),"issue_week":str(ISSUE),"vintage":"latest_revised_not_as_issued","source_files":[ma,ms,mc],"sd_source_comparison":sd_compare,"jurisdiction_count":len(groups),"regions":results}
(OUT/"audit.json").write_text(json.dumps(manifest,indent=2,allow_nan=False))
for r in results:
    if r["jurisdiction"] in DISPLAY:
        print(json.dumps(r),flush=True)
print("All source jurisdictions:",len(groups))
