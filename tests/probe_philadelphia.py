"""Discovery only. No guesses, no private records, no credential or access bypass."""
import csv, io, json, urllib.request, urllib.error, re, collections, hashlib
from html import unescape
BASE="https://healthviz.phila.gov/t/PublicHealth/views/MonkeypoxPublicDashboard/"
def read(url):
    req=urllib.request.Request(url,headers={"User-Agent":"Mozilla/5.0 ResilientShield data source audit","Accept":"*/*"})
    with urllib.request.urlopen(req,timeout=25) as r:
        data=r.read(15_000_001)
        if len(data)>15_000_000: raise ValueError("response too large")
        return data,r.headers.get("Content-Type"),r.geturl()
try:
    b,ct,url=read(BASE+"Story?:embed=yes&:showVizHome=no")
    page=b.decode("utf-8",errors="replace")
    print(json.dumps({"public_story":{"content_type":ct,"url":url,"bytes":len(b),
      "has_tableau_config":"tsConfigContainer" in page,
      "title":re.search(r"<title>(.*?)</title>",page,re.S).group(1) if re.search(r"<title>(.*?)</title>",page,re.S) else None}}))
except Exception as e: print(json.dumps({"public_story_error":str(e)}))
try:
    b,ct,url=read(BASE+"Story.csv?:showVizHome=no")
    if "csv" not in (ct or "").lower(): raise ValueError("not a CSV: "+str(ct))
    rows=list(csv.DictReader(io.StringIO(b.decode("utf-8-sig"))))
    print(json.dumps({"public_csv":{"columns":list(rows[0]) if rows else [],"rows":len(rows),"sha256":hashlib.sha256(b).hexdigest()}}))
except Exception as e: print(json.dumps({"public_csv_error":str(e)}))
# Standard public guest-view API; honor failures, do not attempt access overrides.
try:
    from tableauscraper import TableauScraper
    ts=TableauScraper()
    ts.loads(BASE+"Story")
    wb=ts.getWorkbook()
    for w in wb.worksheets:
        frame=w.data
        print(json.dumps({"worksheet":w.name,"rows":len(frame),"columns":list(frame.columns)}))
except Exception as e: print(json.dumps({"public_worksheet_error":str(e)}))
# Confirm whether Philadelphia is present in the national source before processing.
b,ct,url=read("https://oss.resilientservice.mooo.com/resilentpublic/pathogens/cdc/nndss/raw/mpox/mpox_raw.csv")
rows=list(csv.DictReader(io.StringIO(b.decode("utf-8-sig"))))
locations=sorted({(r.get("location1",""),r.get("states","")) for r in rows})
print(json.dumps({"philadelphia_labels":[p for p in locations if any("philadelphia" in x.lower() for x in p)],
 "pennsylvania_labels":[p for p in locations if any("pennsylvania" in x.lower() for x in p)],
 "m1_flags":dict(collections.Counter(r.get("m1_flag","") for r in rows)),
 "m3_flags":dict(collections.Counter(r.get("m3_flag","") for r in rows))}))
