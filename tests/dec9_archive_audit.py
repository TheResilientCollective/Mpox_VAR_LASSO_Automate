"""Only query the documented mpox object-store prefixes if public listing is allowed."""
import csv, io, hashlib, json, re, urllib.parse, urllib.request, urllib.error, xml.etree.ElementTree as ET
BASE="https://oss.resilientservice.mooo.com/"
def fetch(path,query=None,max_bytes=12_000_000):
    url=BASE+path+("?" + urllib.parse.urlencode(query) if query else "")
    try:
        with urllib.request.urlopen(url,timeout=30) as r:
            raw=r.read(max_bytes+1)
            if len(raw)>max_bytes:raise ValueError("response exceeds limit")
            return raw
    except urllib.error.HTTPError as e:
        print(json.dumps({"path":path,"status":e.code}),flush=True)
    except Exception as e:print(json.dumps({"path":path,"error":type(e).__name__}),flush=True)
def list_prefix(bucket,prefix):
    token=None
    for _ in range(20):
        query={"list-type":"2","prefix":prefix,"max-keys":"1000"}
        if token:query["continuation-token"]=token
        raw=fetch(bucket+"/",query)
        if raw is None:return
        root=ET.fromstring(raw)
        for elem in root.findall(".//{*}Contents"):
            key=elem.findtext("{*}Key")
            if key and key.startswith(prefix):yield key
        token=root.findtext("{*}NextContinuationToken")
        if not token:return
def read_csv(bucket,key):
    raw=fetch(bucket+"/"+urllib.parse.quote(key,safe="/"))
    if raw is None:return
    rows=list(csv.DictReader(io.StringIO(raw.decode("utf-8-sig"))))
    sd=[r for r in rows if (r.get("jurisdiction") or r.get("Jurisdiction"))=="SanDiego"]
    fc=[r for r in sd if r.get("type")=="forecast"]
    print(json.dumps({"key":key,"sha256":hashlib.sha256(raw).hexdigest(),"n":len(rows),"columns":list(rows[0]) if rows else [],"sd_forecasts":fc[:20]}),flush=True)
# Preserve archive identity; never substitute latest output for the requested run.
for bucket,prefix in [("resilientmpox","api_run/"),("resilentpublic","pathogens/mpox/output/"),("resilentpublic","pathogens/mpox/")]:
    keys=list(list_prefix(bucket,prefix))
    matches=[k for k in keys if re.search(r"_run(?:205|305)(?:/|$)",k)]
    print(json.dumps({"bucket":bucket,"prefix":prefix,"count":len(keys),"matching_archives":matches}),flush=True)
    for k in matches:
        if k.endswith(".csv") and ("forecast" in k.lower() or "case_reports" in k.lower()):
            read_csv(bucket,k)
        elif k.endswith("results.json") or k.endswith("runtime_params.json"):
            raw=fetch(bucket+"/"+urllib.parse.quote(k,safe="/"))
            if raw:
                d=json.loads(raw)
                # Never emit secrets or credential-bearing payloads.
                allow=("forecast_origin_date","forecast_date","horizon_weeks","jurisdictions","methods","model_revision","input_sha256","last_data_date","model_jurisdictions","portal_jurisdictions","roll_window","n_lags")
                obj=d.get("summary",d)
                print(json.dumps({"key":k,"sha256":hashlib.sha256(raw).hexdigest(),"metadata":{x:obj[x] for x in allow if x in obj}}),flush=True)
