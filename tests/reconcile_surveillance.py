"""Retrospective source comparison, not a forecast. Outputs aggregate diagnostics only."""
import csv, io, zipfile, xml.etree.ElementTree as ET, datetime as dt, urllib.request, json, re, collections
BASE="https://oss.resilientservice.mooo.com/resilentpublic/"
def get(path):
    with urllib.request.urlopen(BASE+path,timeout=30) as r:
        return list(csv.DictReader(io.StringIO(r.read().decode("utf-8-sig"))))
required=["SanDiego","LA","Philadelphia","Illinois","Colorado","Ohio","Georgia","NewYorkCity","NewJersey","NewYork","Massachusetts"]
alias={"LosAngelesCounty":"LA","Los Angeles County":"LA"}
hist={}
ns={"x":"http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
with zipfile.ZipFile("Paper/data_mpox.xlsx") as z:
    root=ET.fromstring(z.read("xl/worksheets/sheet1.xml"))
    for row in root.findall(".//x:row",ns)[1:]:
        values={}
        for c in row.findall("x:c",ns):
            key=re.match(r"[A-Z]+",c.attrib["r"]).group()
            values[key]="".join(c.itertext())
        if values.get("A") not in required:continue
        day=dt.date(1899,12,30)+dt.timedelta(days=int(float(values["B"])))
        if day.year<2023:continue
        hist[(values["A"],day)]=int(float(values["F"]))
ag=get("latest/pathogens/mpox/aggregated/mpox_aggregated.csv")
live={}
for r in ag:
    j=alias.get(r["Jurisdiction"],r["Jurisdiction"])
    if j not in required or r["Cases"]=="":continue
    key=(j,dt.date.fromisoformat(r["date_week_start"]))
    if key in live:raise ValueError("Duplicate aggregate key")
    live[key]=float(r["Cases"])
raw=get("pathogens/cdc/nndss/raw/mpox/mpox_raw.csv")
# MMWR week starts Sunday; week one contains Jan 4.
def week_start(y,w):
    jan4=dt.date(y,1,4)
    return jan4-dt.timedelta(days=(jan4.weekday()+1)%7)+dt.timedelta(weeks=w-1)
def norm(x):
    s=re.sub("[^a-z]","",x.lower())
    if s in {"newyorkexcludingnewyorkcity","newyorkexclnewyorkcity","newyorkstateexcludingnewyorkcity","newyork"}:return "NewYork"
    return next((j for j in required if j.lower()==s),None)
raw_data={}
conflicts=collections.Counter()
for r in raw:
    j=norm(r.get("location1","")) or norm(r.get("states",""))
    if not j or j in {"SanDiego","LA","Philadelphia"}:continue
    try: day=week_start(int(r["year"]),int(r["week"]))
    except ValueError:continue
    val=r.get("m1","")
    if val.strip().isdigit():v=int(val)
    elif r.get("m1_flag")=="-":v=0 # CDC table reports no cases for the week; not a missing row.
    else:continue
    key=(j,day)
    if key in raw_data and raw_data[key]!=v:
        conflicts[j]+=1
        raw_data[key]=None
    else:raw_data[key]=v
def compare(j,a,b):
    keys=sorted(k for k in a.keys()&b.keys() if k[0]==j and a[k] is not None and b[k] is not None)
    delta=[b[k]-a[k] for k in keys]
    return {"overlap_weeks":len(keys),"equal_weeks":sum(x==0 for x in delta),
        "mae":round(sum(abs(x) for x in delta)/len(delta),3) if delta else None,
        "bias":round(sum(delta)/len(delta),3) if delta else None,
        "first":str(keys[0][1]) if keys else None,"last":str(keys[-1][1]) if keys else None}
for j in required:
    print(json.dumps({"jurisdiction":j,"paper_vs_adjusted":compare(j,hist,live),
        "paper_vs_current_week_raw":compare(j,hist,raw_data),"raw_vs_adjusted":compare(j,raw_data,live),
        "conflicting_raw_keys":conflicts[j]}))

# Compare the actual published legacy outputs against the same snapshot's observation origin.
published=get("latest/pathogens/mpox/forecast/mpox_case_reports.csv")
sd=[r for r in published if r.get("jurisdiction")=="SanDiego"]
obs=sorted([r for r in sd if r.get("type")=="observation"],key=lambda r:r["epiweek_start"])
forecast=[{k:r.get(k) for k in ("epiweek_start","method","predicted","lower_ci","upper_ci")} for r in sd if r.get("type")=="forecast"]
print(json.dumps({"legacy_san_diego_latest_observation":{"date":obs[-1]["epiweek_start"],"cases":obs[-1]["cases"]},
 "legacy_san_diego_forecasts":forecast,
 "overlapping_targets":[r for r in forecast if r["epiweek_start"]<=obs[-1]["epiweek_start"]]}))
