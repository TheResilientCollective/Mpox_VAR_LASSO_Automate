"""Read-only diagnostic: mimic legacy sorted long data -> centered roll -> pivot insertion order.
Check both even-window center conventions, report evidence rather than assume run inputs."""
import csv, io, json, urllib.request, collections, datetime as dt, hashlib
BASE="https://oss.resilientservice.mooo.com/resilentpublic/latest/pathogens/mpox/"
def load(path):
    with urllib.request.urlopen(BASE+path,timeout=45) as r:
        raw=r.read()
        print(json.dumps({"source":path,"sha256":hashlib.sha256(raw).hexdigest(),"last_modified":r.headers.get("Last-Modified")}))
    return list(csv.DictReader(io.StringIO(raw.decode("utf-8-sig"))))
published=load("forecast/mpox_case_reports.csv")
aggregate=load("aggregated/mpox_aggregated.csv")
for name,rows in [("published_observations",[(r["jurisdiction"],r["epiweek_start"],r["cases"]) for r in published if r["type"]=="observation"]),("current_aggregate",[(r["Jurisdiction"],r["date_week_start"],r["Cases"]) for r in aggregate])]:
    groups=collections.defaultdict(list)
    for j,d,c in sorted(rows):
        groups[j].append((d,float(c) if c else None))
    print(json.dumps({"input":name,"n_jurisdictions":len(groups),"sd_last":groups["SanDiego"][-6:]}))
    for center in (1,2):
        wide={}
        for j,g in groups.items():
            for i in range(len(g)-3):
                w=g[i:i+4]
                if any(c is None for _,c in w):continue
                day=w[center][0]
                wide.setdefault(day,{})[j]=sum(c for _,c in w)/4
        actual_last=list(wide)[-1]; max_date=max(wide)
        missing=[j for j in groups if j not in wide[actual_last]]
        sd_missing="SanDiego" not in wide[actual_last]
        sd_raw=wide[actual_last].get("SanDiego")
        result={"input":name,"center_offset":center,"pivot_tail":list(wide)[-8:],"tail_date":actual_last,
          "max_date":max_date,"legacy_target":str(dt.date.fromisoformat(max_date)+dt.timedelta(days=14)),
          "sd_missing_before_zero_fill":sd_missing,"sd_last_row_before_fill":sd_raw,
          "legacy_naive_sd":wide[actual_last].get("SanDiego",0),"legacy_naive_sd_sorted":wide[max_date].get("SanDiego",0),
          "missing_on_pivot_tail":len(missing),"missing_jurisdictions":missing,"jurisdictions":len(groups),
          "raw_sd_latest":groups["SanDiego"][-1],"sd_last4_mean":sum(c for _,c in groups["SanDiego"][-4:])/4}
        print(json.dumps(result))
print(json.dumps({"published_forecasts":[r for r in published if r["jurisdiction"]=="SanDiego" and r["type"]=="forecast"]}))
