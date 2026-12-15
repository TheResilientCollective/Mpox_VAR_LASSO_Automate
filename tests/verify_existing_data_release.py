"""Read-only operational acceptance on the existing production data feeds and staging result."""
import csv,io,json,urllib.request,datetime as dt,hashlib,math
from zoneinfo import ZoneInfo
BASE="https://oss.resilientservice.mooo.com/resilentpublic/latest/pathogens/mpox/"
MANIFEST="https://raw.githubusercontent.com/TheResilientCollective/Mpox_VAR_LASSO_Automate/staging/mpox-output/staging-output/status.json"
def fetch(url):
    with urllib.request.urlopen(url,timeout=40) as r:return r.read()
def read(raw):return list(csv.DictReader(io.StringIO(raw.decode("utf-8-sig"))))
sd,agg,pub=[fetch(BASE+p) for p in ("california/mpox_sd_weekly_basic.csv","aggregated/mpox_aggregated.csv","forecast/mpox_case_reports.csv")]
def dates(rows,j="SanDiego"):
    out={}
    for r in rows:
        if (r.get("Jurisdiction") or r.get("jurisdiction"))!=j:continue
        if r.get("type")=="forecast":continue
        t=dt.date.fromisoformat(r.get("date_week_start") or r["epiweek_start"])
        n=float(r.get("Cases") or r["cases"])
        assert t.weekday()==6 and t not in out and math.isfinite(n) and n>=0 and n.is_integer(),r
        out[t]=int(n)
    return out
local=dates(read(sd));ag=dates(read(agg));legacy=dates(read(pub))
assert local==ag,"Local SD and aggregate disagree; do not release"
assert all((b-a).days==7 for a,b in zip(sorted(local),sorted(local)[1:]))
d=json.loads(fetch(MANIFEST))
assert d["schema_version"]==1 and d["stage"]=="staging" and d["publishable"] is False
assert d["source_sha256"]["sd"]==hashlib.sha256(sd).hexdigest(),"Staging model input changed; rerun against current data"
assert d["source_sha256"]["aggregate"]==hashlib.sha256(agg).hexdigest(),"Aggregate changed; rerun against current data"
today=dt.datetime.now(ZoneInfo("America/Los_Angeles")).date()
issue_week=today-dt.timedelta(days=(today.weekday()+1)%7)
origin=dt.date.fromisoformat(d["origin"]);target=dt.date.fromisoformat(d["target"])
assert origin==max(t for t in local if t<issue_week)
assert target-origin==dt.timedelta(days=14)
assert all(local[dt.date.fromisoformat(o["date"])]==o["cases"] for o in d["observations"])
assert d["reference_status"]=="withheld" # until the complete original cohort can be certified
models={m["method"]:m for m in d["models"] if m["status"]=="experimental"}
assert {"AR_LASSO","NB_AR_LASSO","ARIMA","NAIVE"}<=set(models)
for m in models.values():
    assert m["origin"]==str(origin) and m["target"]==str(target)
    assert math.isfinite(m["predicted"]) and m["predicted"]>=0
assert models["NAIVE"]["predicted"]==local[origin]
assert models.get("VAR_LASSO",{}).get("variant")!="reference_11_series"
replay=[]
for r in read(pub):
    if r.get("jurisdiction")!="SanDiego" or r.get("type")!="forecast" or r.get("method")!="NAIVE":continue
    t=dt.date.fromisoformat(r["epiweek_start"]);o=t-dt.timedelta(days=14)
    replay.append(dict(target=str(t),origin=str(o),published=float(r["predicted"]),corrected_raw_persistence=local.get(o),actual=local.get(t)))
print(json.dumps(dict(status="passed_existing_data_validation",local_weeks=len(local),latest=str(max(local)),latest_count=local[max(local)],origin=str(origin),target=str(target),target_relation=d["target_relation"],models={k:m["predicted"] for k,m in models.items()},same_target_persistence_replay=replay,reference_status=d["reference_status"],reference_reason=d["reason"],source_hashes=d["source_sha256"]),indent=2))
