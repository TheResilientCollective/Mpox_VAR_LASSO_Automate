"""Complete jurisdiction-level coverage audit on the archived CDC data vintage.
No changes to production data or model. Separate raw reporting from incidence.
"""
import csv, collections, json, pathlib, hashlib, urllib.request, io
from cdc_mpox_shadow import decode
OUT=pathlib.Path("coverage-audit");OUT.mkdir(exist_ok=True)
def index(path):
    out={}
    with open(path,encoding="utf-8-sig") as f:
        for r in csv.DictReader(f):
            if int(r["year"])!=2026:continue
            key=(r["states"].strip().upper(),int(r["week"]))
            if key in out:raise ValueError("Duplicate CDC row: "+str(key))
            out[key]=tuple((r.get(k),r.get(k+"_flag"),decode(r.get(k),r.get(k+"_flag"))) for k in ("m1","m3","m4"))
    return out
stored=index("prior-audit/stored_cdc.csv");direct=index("prior-audit/direct_cdc.csv")
rows=[]
for j in sorted({k[0] for k in stored.keys()|direct.keys()}):
    s={k[1]:v for k,v in stored.items() if k[0]==j};d={k[1]:v for k,v in direct.items() if k[0]==j}
    overlap=s.keys()&d.keys()
    mismatch=[w for w in sorted(overlap) if tuple((x[1],x[2]) for x in s[w])!=tuple((x[1],x[2]) for x in d[w])]
    last=max(d,default=None)
    rows.append(dict(jurisdiction=j,stored_weeks=len(s),direct_weeks=len(d),matched=len(overlap)-len(mismatch),mismatch_weeks=mismatch,stored_only=sorted(s.keys()-d.keys()),direct_only=sorted(d.keys()-s.keys()),latest_direct_week=last,latest_reported_value=d[last][0][2] if last else None,latest_flag=d[last][0][1] if last else None))
summary=dict(jurisdictions=len(rows),matched=sum(r["matched"] for r in rows),mismatches=sum(len(r["mismatch_weeks"]) for r in rows),stored_only=sum(len(r["stored_only"]) for r in rows),direct_only=sum(len(r["direct_only"]) for r in rows),latest_flags=dict(collections.Counter(r["latest_flag"] for r in rows)),rows=rows,incidence_certified=False)
(OUT/"cdc_coverage.json").write_text(json.dumps(summary,indent=2));print(json.dumps({k:v for k,v in summary.items() if k!="rows"}))
for r in rows:
    if r["mismatch_weeks"] or r["stored_only"] or r["direct_only"]:print(json.dumps(r))
# Check alternate official state product schema and coverage, never substitute.
base="https://data.chhs.ca.gov/dataset/69277d43-70f9-4a8b-ad44-f12f9d1180a4/resource/"
for name,suffix in [("cdph_dictionary","3908430e-d83c-4b8a-95b3-f19890807b1d/download/mpox-odp-data-dictionary.csv"),("cdph_data","8a6f589d-73c5-4f7c-a4c8-ef8c5d8bba82/download/mpox.csv")]:
    try:
        with urllib.request.urlopen(base+suffix,timeout=60) as r:
            b=r.read(40000001);modified=r.headers.get("Last-Modified")
        if len(b)>40000000:raise ValueError("Oversize")
        reader=csv.DictReader(io.StringIO(b.decode("utf-8-sig")));data=list(reader)
        if not data or not reader.fieldnames:raise ValueError("No CSV records")
        info=dict(source=name,sha256=hashlib.sha256(b).hexdigest(),modified=modified,columns=reader.fieldnames,rows=len(data))
        if name=="cdph_dictionary":info["dictionary"]=data[:100]
        else:
            info["column_examples"]={k:sorted({str(r[k]) for r in data})[:12] for k in reader.fieldnames}
            info["date_ranges"]={k:[min(r[k] for r in data if r[k]),max(r[k] for r in data if r[k])] for k in reader.fieldnames if "date" in k.lower() and any(r[k] for r in data)}
        (OUT/(name+".json")).write_text(json.dumps(info,indent=2));print(json.dumps(info))
    except Exception as e:
        print("Alternate source not verified:",name,repr(e))
