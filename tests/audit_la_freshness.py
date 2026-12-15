"""Read-only check of LA county upstream freshness; never publishes data."""
import ast,csv,datetime as dt,io,json,urllib.request,collections
BASE="https://oss.resilientservice.mooo.com/resilentpublic/latest/pathogens/mpox/"
SOURCE="https://raw.githubusercontent.com/TheResilientCollective/resilient_workflows_public/b9a71abc24a87a318a8f7f7585ee1320fca808c9/workflows/pathogens/src/pathogens/assets/mpox_others.py"
def get(url):
    with urllib.request.urlopen(url,timeout=40) as r:return r.read(),r.headers.get("Last-Modified")
def csv_rows(path):
    raw,modified=get(BASE+path)
    rows=[r for r in csv.DictReader(io.StringIO(raw.decode("utf-8-sig"))) if r["Jurisdiction"] in {"LA","LosAngelesCounty","Los Angeles County"}]
    rows.sort(key=lambda x:x["date_week_start"])
    print(json.dumps({"source":path,"last_modified":modified,"rows":len(rows),"last_eight":rows[-8:]}),flush=True)
    return rows
a=csv_rows("california/mpox_la_weekly_basic.csv")
b=csv_rows("aggregated/mpox_aggregated.csv")
print("Stored county vs aggregate count match:",{r["date_week_start"]:r["Cases"] for r in a}=={r["date_week_start"]:r["Cases"] for r in b},flush=True)
# Extract the existing public PowerBI request literally, without executing Dagster or writing S3.
raw,_=get(SOURCE)
fn=next(n for n in ast.parse(raw.decode()).body if isinstance(n,ast.FunctionDef) and n.name=="mpox_la_powerbi")
vals={}
for n in fn.body:
    if isinstance(n,ast.Assign) and len(n.targets)==1 and isinstance(n.targets[0],ast.Name) and n.targets[0].id in {"base_url","resource_key","payload"}:
        vals[n.targets[0].id]=ast.literal_eval(n.value)
req=urllib.request.Request(vals["base_url"],data=json.dumps(vals["payload"]).encode(),headers={"Content-Type":"application/json","x-powerbi-resourcekey":vals["resource_key"]},method="POST")
with urllib.request.urlopen(req,timeout=60) as response:data=json.load(response)
rows=data["results"][0]["result"]["data"]["dsr"]["DS"][0]["PH"][1]["DM1"]
# Use current parser's date/count shape, report missing rather than fill.
out=[]
for r in rows:
    c=r.get("C",[])
    if not c or not isinstance(c[0],(int,float)):continue
    try:d=dt.datetime.fromtimestamp(c[0]/1000,dt.timezone.utc).date()
    except (ValueError,OverflowError,OSError):continue
    if not 2022<=d.year<=dt.date.today().year:continue
    week=d-dt.timedelta(days=(d.weekday()+1)%7)
    count=c[1] if len(c)>=2 and isinstance(c[1],(int,float)) else None
    out.append((str(week),count))
out.sort()
assert out,"No decodable county dates"
print(json.dumps({"direct_county_rows":len(out),"latest_nonmissing":max((d for d,c in out if c is not None),default=None),"last_twelve":out[-12:],"duplicate_weeks":[d for d,n in collections.Counter(d for d,c in out).items() if n>1]}),flush=True)
