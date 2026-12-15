"""Assess whether corrected public products actually support a ten-series fit.
Never impute missing/negative counts, mix CDC products, or claim a revised
snapshot was known historically. Probe CDPH county data without substituting it.
"""
import csv,datetime as dt,io,json,pathlib,urllib.request,hashlib
from collections import Counter
from cdc_mpox_shadow import transform,MAP,URL
from zoneinfo import ZoneInfo
OUT=pathlib.Path("corrected-panel-audit");OUT.mkdir(exist_ok=True)
AGG="https://oss.resilientservice.mooo.com/resilentpublic/latest/pathogens/mpox/aggregated/mpox_aggregated.csv"
CDPH="https://data.chhs.ca.gov/dataset/69277d43-70f9-4a8b-ad44-f12f9d1180a4/resource/8a6f589d-73c5-4f7c-a4c8-ef8c5d8bba82/download/mpox.csv"
DICT="https://data.chhs.ca.gov/dataset/69277d43-70f9-4a8b-ad44-f12f9d1180a4/resource/3908430e-d83c-4b8a-95b3-f19890807b1d/download/mpox-odp-data-dictionary.csv"
cohort=sorted(set(MAP.values())|{"LA","SanDiego"})
today=dt.datetime.now(ZoneInfo("America/Los_Angeles")).date()
issue=today-dt.timedelta(days=(today.weekday()+1)%7)
def fetch(url,name):
    with urllib.request.urlopen(url,timeout=50) as r:
        b=r.read(40_000_001)
        if len(b)>40_000_000:raise ValueError("oversize")
        meta=dict(url=url,sha256=hashlib.sha256(b).hexdigest(),last_modified=r.headers.get("Last-Modified"))
    (OUT/name).write_bytes(b)
    return list(csv.DictReader(io.StringIO(b.decode("utf-8-sig")))),meta
raw,rawmeta=fetch(URL,"cdc_raw.csv")
agg,aggmeta=fetch(AGG,"aggregate.csv")
local={}
for r in agg:
    j=r["Jurisdiction"]
    if j in ("LosAngelesCounty","Los Angeles County"):j="LA"
    if j not in ("LA","SanDiego"):continue
    d=dt.date.fromisoformat(r["date_week_start"][:10])
    if (j,d) in local:raise ValueError("Duplicate local record")
    x=r["Cases"]
    v=float(x) if x not in ("","NA","NaN") else None
    local[j,d]=int(v) if v is not None and v>=0 and v.is_integer() else None
rows=transform(raw)
results=[]
for product in ("reported_week","current_year_ytd","prior_year_ytd"):
    data=dict(local)
    for r in rows:
        if r["product"]!=product:continue
        v=r.get("value" if product=="reported_week" else "net_weekly_change")
        data[r["jurisdiction"],dt.date.fromisoformat(r["date_week_start"])]=v if v is not None and v>=0 else None
    valid={k:v for k,v in data.items() if v is not None and k[1]<issue}
    last={j:max((d for k,d in valid if k==j),default=None) for j in cohort}
    first={j:min((d for k,d in valid if k==j),default=None) for j in cohort}
    if any(x is None for x in last.values()) or any(x is None for x in first.values()):
        print(product,"missing series");continue
    start=max(first.values());end=min(last.values())
    dates=[];d=start
    while d<=end:dates.append(d);d+=dt.timedelta(days=7)
    runs=[];run=[]
    for d in dates:
        if all((j,d) in valid for j in cohort):run.append(d)
        elif run:runs.append(run);run=[]
    if run:runs.append(run)
    longest=max(runs,key=len,default=[])
    terminal=runs[-1] if runs and runs[-1][-1]==end else []
    target=end+dt.timedelta(days=14)
    result=dict(product=product,first={j:str(x) for j,x in first.items()},latest={j:str(x) for j,x in last.items()},
        common_start=str(start),common_end=str(end),calendar_weeks=len(dates),
        missing_by_jurisdiction={j:sum((j,d) not in valid for d in dates) for j in cohort},
        longest_complete_weeks=len(longest),longest_start=str(longest[0]) if longest else None,
        longest_end=str(longest[-1]) if longest else None,terminal_complete_weeks=len(terminal),
        target=str(target),issue_week=str(issue),usable_target=target>=issue and target>last["SanDiego"],
        full_panel_eligible=len(dates)>=52 and len(terminal)==len(dates),
        semantics="reported cases" if product=="reported_week" else "signed cumulative net changes; not incidence")
    print(json.dumps(result));results.append(result)
    # Always archive explicit values/missingness; no candidate forecast if incomplete.
    with (OUT/(product+"_panel.csv")).open("w") as f:
        w=csv.writer(f);w.writerow(["Jurisdiction","date_week_start","Cases"])
        for d in dates:
            for j in cohort:w.writerow([j,str(d),valid.get((j,d))])
probe={}
for url,name in [(CDPH,"cdph.csv"),(DICT,"cdph_dictionary.csv")]:
    try:
        a,m=fetch(url,name);cols=list(a[0]) if a else []
        probe[name]=dict(metadata=m,rows=len(a),columns=cols)
        if name=="cdph_dictionary.csv":probe[name]["dictionary_preview"]=a[:40]
        else:
            # Only aggregate public schema/value domains, no assumption that geography or date is comparable.
            probe[name]["domains"]={k:sorted({r.get(k,"") for r in a})[:30] for k in cols if any(t in k.lower() for t in ("geo","county","period","metric","category","date_type","time","measure"))}
    except Exception as e:probe[name]={"error":str(e)}
print("CDPH probe:",json.dumps(probe))
(OUT/"audit.json").write_text(json.dumps(dict(publishable=False,cdc=rawmeta,aggregate=aggmeta,results=results,cdph=probe),indent=2))
print("No forecasts published. Complete-panel eligibility is numerical only, not source certification.")
