"""Read public CDC as-published notification rows; audit aliases and flags.
Never interpret report-week rows as an episode-week reporting triangle.
"""
import csv, hashlib, json, pathlib, urllib.parse, urllib.request, datetime
from collections import Counter, defaultdict
BASE="https://data.cdc.gov/resource/x9gk-5huc.json"
FIELDS="states,year,week,label,m1,m1_flag,m2,m2_flag,m3,m3_flag,m4,m4_flag,location1,location2,sort_order,geocode"
def fetch():
    rows=[];offset=0
    while True:
        query={"$select":FIELDS,"$where":"label='Mpox'","$order":":id","$limit":5000,"$offset":offset}
        with urllib.request.urlopen(BASE+"?"+urllib.parse.urlencode(query),timeout=90) as r:
            page=json.load(r)
        if not page:break
        rows.extend(page);offset+=len(page)
        if len(page)<5000:break
    if not rows:raise ValueError("Empty CDC response")
    keys=[(r.get("year"),r.get("week"),r.get("location1")) for r in rows]
    if len(set(keys))!=len(keys):raise ValueError("Duplicate source keys; investigate before harmonization")
    return rows
def profile(rows):
    groups=defaultdict(list)
    for r in rows:groups[r.get("location1")].append(r)
    result={}
    for k,rs in groups.items():
        result[str(k)]={"rows":len(rs),"states":sorted({str(r.get("states")) for r in rs}),"location2":sorted({str(r.get("location2")) for r in rs}),"geocodes":sorted({str(r.get("geocode")) for r in rs}),"years":dict(Counter(r["year"] for r in rs)),
         "m1_flags":dict(Counter(r.get("m1_flag","<absent>") for r in rs)),"m3_flags":dict(Counter(r.get("m3_flag","<absent>") for r in rs))}
    return result
if __name__=="__main__":
    rows=fetch(); out=pathlib.Path("research-results/cdc");out.mkdir(parents=True,exist_ok=True)
    raw=json.dumps(rows,sort_keys=True,separators=(",",":")).encode()
    (out/"notification_rows.json").write_bytes(raw)
    p=profile(rows)
    manifest={"retrieved_at":datetime.datetime.now(datetime.timezone.utc).isoformat(),"source":BASE,"sha256":hashlib.sha256(raw).hexdigest(),"rows":len(rows),"classification":"as-published weekly notification tables retrieved today; not event-date revision triangles","groups":p}
    (out/"manifest.json").write_text(json.dumps(manifest,indent=2))
    print("Rows:",len(rows),"SHA256:",manifest["sha256"])
    for k,v in p.items():
        if any(s in k.lower() for s in ("mariana","new york","newyork")):print(k,json.dumps(v))
    print("m1 flags",dict(Counter(r.get("m1_flag","<absent>") for r in rows)))
    print("m3 flags",dict(Counter(r.get("m3_flag","<absent>") for r in rows)))
