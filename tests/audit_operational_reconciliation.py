"""Read-only source reconciliation; retain CDC report counts separately from episode counts.
No model change, no storage writes outside local evidence directory.
"""
import csv, datetime as dt, io, json, hashlib, pathlib, urllib.request, urllib.parse, collections
from cdc_mpox_shadow import decode, week_start, URL
OUT=pathlib.Path("operational-reconciliation");OUT.mkdir(exist_ok=True)
BASE="https://oss.resilientservice.mooo.com/resilentpublic/"
AGG=BASE+"latest/pathogens/mpox/aggregated/mpox_aggregated.csv"
REGIONS={"NEW YORK CITY":"NewYorkCity","NEW YORK (EXCLUDING NEW YORK CITY)":"NewYork","NEW YORK":"NewYork","GEORGIA":"Georgia","ILLINOIS":"Illinois","NEW JERSEY":"NewJersey","COLORADO":"Colorado","MASSACHUSETTS":"Massachusetts","OHIO":"Ohio","WASHINGTON":"Washington","TEXAS":"Texas","FLORIDA":"Florida","PHILADELPHIA":"Philadelphia"}
def get(url,name):
    with urllib.request.urlopen(url,timeout=60) as r:
        b=r.read(40000001); modified=r.headers.get("Last-Modified")
    if len(b)>40000000:raise ValueError("oversize source")
    (OUT/name).write_bytes(b)
    print(json.dumps(dict(source=name,sha256=hashlib.sha256(b).hexdigest(),modified=modified)),flush=True)
    return list(csv.DictReader(io.StringIO(b.decode("utf-8-sig"))))
def key(r):return REGIONS.get(r["states"].strip().upper()),week_start(int(r["year"]),int(r["week"])).isoformat()
def cdc_index(rows):
    out={}
    for r in rows:
        k=key(r)
        if k[0] is None:continue
        if k in out:raise ValueError("duplicate CDC key: "+str(k))
        out[k]=dict(reported=decode(r.get("m1"),r.get("m1_flag")),flag=r.get("m1_flag"),ytd=decode(r.get("m3"),r.get("m3_flag")),prior_ytd=decode(r.get("m4"),r.get("m4_flag")))
    return out
raw=get(URL,"stored_cdc.csv");agg=get(AGG,"aggregate.csv")
# Query the authoritative data service independently of our stored CDC export.
q={"$where":"upper(label) like '%MPOX%' AND year = '2026'","$limit":10000}
try:
    direct=get("https://data.cdc.gov/resource/x9gk-5huc.csv?"+urllib.parse.urlencode(q),"direct_cdc.csv")
    if not direct:raise ValueError("No matching direct CDC rows")
    fresh=cdc_index(direct)
except Exception as e:
    fresh={};print("DIRECT CDC CHECK BLOCKED:",repr(e),flush=True)
stored=cdc_index(raw)
a={}
for r in agg:
    j=r["Jurisdiction"];d=r["date_week_start"][:10]
    k=(j,d)
    if k in a:raise ValueError("duplicate aggregate "+str(k))
    a[k]=dict(value=r["Cases"],source=r.get("source_name"),week_type=r.get("Week_Type"))
def n(x):
    try:return float(x)
    except (ValueError,TypeError):return None
rows=[]
for j in sorted(set(REGIONS.values())):
    dates=sorted(d for k,d in (stored.keys()|fresh.keys()) if k==j)[-8:]
    for d in dates:
        s=stored.get((j,d),{});f=fresh.get((j,d),{});v=a.get((j,d),{})
        prev=(dt.date.fromisoformat(d)-dt.timedelta(days=7)).isoformat()
        prev_ytd=stored.get((j,prev),{}).get("ytd")
        change=None if s.get("ytd") is None or prev_ytd is None else s["ytd"]-prev_ytd
        rows.append(dict(jurisdiction=j,week=d,stored=s,direct=f,aggregate=v,ytd_net_change=change,stored_direct_match=s==f if s and f else None,aggregate_matches_reported=n(v.get("value"))==s.get("reported") if v and s else None))
for r in rows:print(json.dumps(r),flush=True)
for j,path in [("SanDiego","mpox_sd_weekly_basic.csv"),("LosAngelesCounty","mpox_la_weekly_basic.csv")]:
    try:
        local=get(BASE+"latest/pathogens/mpox/california/"+path,path)
        latest=sorted(local,key=lambda x:x["date_week_start"])[-8:]
        print(json.dumps(dict(county=j,recent=[dict(row=r,aggregate=a.get((j,r["date_week_start"][:10]))) for r in latest])),flush=True)
    except Exception as e:print("COUNTY ASSET CHECK BLOCKED:",j,repr(e),flush=True)
(OUT/"reconciliation.json").write_text(json.dumps(rows,indent=2))
# Original run evidence: latest public output is a separate artifact; never infer a run ID from it.
try:
    legacy=get(BASE+"latest/pathogens/mpox/forecast/mpox_case_reports.csv","legacy_latest.csv")
    print(json.dumps(dict(legacy_sd_forecasts=[r for r in legacy if r.get("jurisdiction")=="SanDiego" and r.get("type")=="forecast"])),flush=True)
except Exception as e:print("LEGACY LATEST CHECK BLOCKED:",repr(e),flush=True)
