"""Read public CDC as-published notification rows; audit aliases and flags.
Never interpret report-week rows as an episode-week reporting triangle.
"""
import csv, hashlib, json, pathlib, urllib.parse, urllib.request, datetime
from collections import Counter, defaultdict
BASE="https://data.cdc.gov/resource/x9gk-5huc.json"
FIELDS=":id,states,year,week,label,m1,m1_flag,m2,m2_flag,m3,m3_flag,m4,m4_flag,location1,location2,sort_order,geocode"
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
    ids=[r.get(":id") for r in rows]
    if None in ids or len(set(ids))!=len(ids):raise ValueError("Unstable source pagination: missing or repeated row ID")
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
    keys=defaultdict(list)
    for r in rows:
        # CDC aggregate rows have location2, not location1. Keep level explicit.
        level="reporting_area" if r.get("location1") else "aggregate"
        name=r.get("location1") or r.get("location2") or r.get("states")
        keys[(r.get("year"),r.get("week"),level,name)].append(r)
    duplicates=[{"key":k,"rows":v,"identical_payload":len({json.dumps({a:b for a,b in r.items() if a!=":id"},sort_keys=True) for r in v})==1} for k,v in keys.items() if len(v)>1]
    (out/"duplicate_keys.json").write_text(json.dumps(duplicates,indent=2))
    print("Duplicate source groups:",len(duplicates),"rows:",sum(len(d["rows"]) for d in duplicates),"conflicting payload groups:",sum(not d["identical_payload"] for d in duplicates))
    for d in duplicates[:3]:print("Duplicate example",json.dumps(d))
    # Numeric payload and flag coexist in 2024; do not let a flag alone erase it.
    for field in ("m1","m3","m4"):
        print(field,"value/flag combinations",dict(Counter(("numeric" if r.get(field) not in (None,"") else "missing")+"|"+r.get(field+"_flag","<absent>") for r in rows)))
    manifest={"retrieved_at":datetime.datetime.now(datetime.timezone.utc).isoformat(),"source":BASE,"sha256":hashlib.sha256(raw).hexdigest(),"rows":len(rows),"classification":"as-published weekly notification tables retrieved today; not event-date revision triangles","groups":p,"duplicate_groups":len(duplicates),"harmonization_ready":not duplicates}
    (out/"manifest.json").write_text(json.dumps(manifest,indent=2))
    print("Rows:",len(rows),"SHA256:",manifest["sha256"])
    for k,v in p.items():
        if any(s in k.lower() for s in ("mariana","new york","newyork")):print(k,json.dumps(v))
    print("m1 flags",dict(Counter(r.get("m1_flag","<absent>") for r in rows)))
    print("m3 flags",dict(Counter(r.get("m3_flag","<absent>") for r in rows)))
