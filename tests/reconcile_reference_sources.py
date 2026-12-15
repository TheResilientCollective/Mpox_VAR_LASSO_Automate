"""Reconcile the November 13 manuscript workbook against candidate feeds.
Manuscript §4.1: CDC data as released, by report week, no adjustment.
No replacement, interpolation, zero fill or publication of candidate data.
"""
import csv, datetime as dt, hashlib, io, json, pathlib, urllib.request
from collections import Counter
from decimal import Decimal
from openpyxl import load_workbook
PREDICTORS=("NewYorkCity","LA","Georgia","Illinois","NewJersey","SanDiego","Philadelphia","Colorado","Massachusetts","Ohio","NewYork")
WORKBOOK=pathlib.Path("Paper/data_mpox.xlsx")
OUT=pathlib.Path("reference-input-audit");OUT.mkdir(exist_ok=True)
AGG="https://oss.resilientservice.mooo.com/resilentpublic/latest/pathogens/mpox/aggregated/mpox_aggregated.csv"
RAW="https://oss.resilientservice.mooo.com/resilentpublic/pathogens/cdc/nndss/raw/mpox/mpox_raw.csv"
def sha(b):return hashlib.sha256(b).hexdigest()
def fetch(url):
    with urllib.request.urlopen(url,timeout=60) as r:
        b=r.read(25_000_001)
        if len(b)>25_000_000:raise ValueError("Oversize source")
        return b,r.headers.get("Last-Modified")
def count(x):
    if x is None or str(x).strip() in ("","NA","NaN"):return None
    n=Decimal(str(x))
    if not n.is_finite() or n<0 or n!=n.to_integral_value():raise ValueError("Invalid count "+str(x))
    return int(n)
def date(x):
    d=dt.date.fromisoformat(str(x)[:10])
    if d.weekday()!=6:raise ValueError("Non-Sunday "+str(x))
    return d
def add(dst,j,d,v):
    k=(j,d)
    if k in dst:raise ValueError("Duplicate key "+str(k))
    dst[k]=v
def mmwr(y,w):
    a=dt.date(int(y),1,4)
    return a-dt.timedelta(days=(a.weekday()+1)%7)+dt.timedelta(weeks=int(w)-1)
def audit(j,h,s):
    a={d:v for (k,d),v in h.items() if k==j}
    b={d:v for (k,d),v in s.items() if k==j}
    last=max(a)
    common=sorted(set(a)&set(b))
    known=[d for d in common if b[d] is not None]
    mismatch=[{"week":str(d),"original":a[d],"candidate":b[d]} for d in known if a[d]!=b[d]]
    after=sorted(d for d,v in b.items() if d>last and v is not None)
    expected=[];d=last+dt.timedelta(days=7)
    while after and d<=after[-1]:expected.append(d);d+=dt.timedelta(days=7)
    return {"jurisdiction":j,"original_start":str(min(a)),"original_end":str(last),
        "original_rows":len(a),"candidate_rows":len(b),"candidate_latest":str(max(b)) if b else None,
        "overlap":len(common),"overlap_known":len(known),"overlap_equal":len(known)-len(mismatch),
        "mismatches":mismatch,"extension_observed_weeks":len(after),
        "extension_missing_weeks":[str(d) for d in expected if b.get(d) is None],
        "eligible_for_automatic_splice":False}
wb=load_workbook(WORKBOOK,read_only=True,data_only=True)
it=wb.active.values;headers=next(it);hist={}
for row in it:
    r=dict(zip(headers,row))
    if r.get("Jurisdiction") in PREDICTORS and r.get("Year",0)>=2023:
        add(hist,r["Jurisdiction"],date(r["date_week_start"]),count(r["Cases"]))
assert len(hist)==1078 and all(v is not None for v in hist.values())
with (OUT/"original_reference.csv").open("w") as f:
    w=csv.writer(f);w.writerow(("Jurisdiction","date_week_start","Cases"))
    w.writerows((j,str(d),v) for (j,d),v in sorted(hist.items()))
agg,agg_modified=fetch(AGG);raw,raw_modified=fetch(RAW)
(OUT/"aggregate_source.csv").write_bytes(agg);(OUT/"cdc_raw_source.csv").write_bytes(raw)
a={}
for r in csv.DictReader(io.StringIO(agg.decode("utf-8-sig"))):
    j=r["Jurisdiction"]
    if j in ("LosAngelesCounty","Los Angeles County"):j="LA"
    if j in PREDICTORS:add(a,j,date(r["date_week_start"]),count(r["Cases"]))
mapping={"NEW YORK CITY":"NewYorkCity","NEW YORK":"NewYork","NEW YORK (EXCLUDING NEW YORK CITY)":"NewYork","GEORGIA":"Georgia","ILLINOIS":"Illinois","NEW JERSEY":"NewJersey","COLORADO":"Colorado","MASSACHUSETTS":"Massachusetts","OHIO":"Ohio"}
b={};flags=Counter()
for r in csv.DictReader(io.StringIO(raw.decode("utf-8-sig"))):
    j=mapping.get(r.get("states","").strip().upper())
    if not j:continue
    flag=(r.get("m1_flag") or "").strip();v=count(r.get("m1"))
    flags[(j,flag or "unflagged")]+=1
    # NNDSS 'no cases' flag is zero only if it agrees with the numerical field.
    # An unavailable or conflicting row remains missing in this audit.
    v=v if flag=="" else (0 if flag=="-" and v in (None,0) else None)
    add(b,j,mmwr(r["year"],r["week"]),v)
report={"status":"blocked_pending_source_equivalence","workbook_sha256":sha(WORKBOOK.read_bytes()),
        "manuscript_definition":"CDC as-released weekly report counts, no aggregation or adjustment; NY excludes NYC",
        "source_vintages":{"aggregate":{"url":AGG,"sha256":sha(agg),"last_modified":agg_modified},
                           "nndss":{"url":RAW,"sha256":sha(raw),"last_modified":raw_modified}},
        "aggregate":[audit(j,hist,a) for j in PREDICTORS],
        "nndss_report_week":[audit(j,hist,b) for j in PREDICTORS],
        "flags":[{"jurisdiction":j,"flag":f,"rows":n} for (j,f),n in sorted(flags.items())]}
(OUT/"reconciliation.json").write_text(json.dumps(report,indent=2))
for source in ("aggregate","nndss_report_week"):
    print(source)
    for x in report[source]:
        print(json.dumps({k:v for k,v in x.items() if k not in ("mismatches","extension_missing_weeks")}|{"extension_gap_count":len(x["extension_missing_weeks"])}))
print("No model-ready file emitted. Original workbook retained; require source equivalence before extending.")
