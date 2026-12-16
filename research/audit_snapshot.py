"""Read-only coverage audit for one frozen surveillance snapshot.

This is NOT a historical vintage series or an estimate of reporting completeness.
No geographic aliases are merged, missing weeks filled, or predictors selected.
"""
import argparse
import collections
import csv
import datetime as dt
import hashlib
import json
import pathlib
import re

def date(s):
    d=dt.date.fromisoformat(s)
    if d.isoformat()!=s or d.weekday()!=6:
        raise ValueError(f"Invalid epiweek {s!r}")
    return d

def audit(path, as_of, expected_sha):
    raw=path.read_bytes()
    sha=hashlib.sha256(raw).hexdigest()
    if sha!=expected_sha:
        raise ValueError("Snapshot fingerprint mismatch")
    groups=collections.defaultdict(dict)
    sources=collections.defaultdict(set)
    issue_week=as_of-dt.timedelta(days=(as_of.weekday()+1)%7)
    for r in csv.DictReader(raw.decode("utf-8-sig").splitlines()):
        j=r["Jurisdiction"]; d=date(r["date_week_start"])
        if not j or d in groups[j]:
            raise ValueError(f"Empty/duplicate jurisdiction-week: {j} {d}")
        x=r["Cases"].strip()
        v=None if x in ("","NA","NaN") else float(x)
        if v is not None and (v<0 or not v.is_integer()):
            raise ValueError(f"Invalid count: {j} {d}")
        groups[j][d]=v
        sources[j].add(r.get("source_name","") or "unspecified")
    result=[]
    for j, series in sorted(groups.items()):
        observed=sorted(d for d,v in series.items() if v is not None and d<issue_week)
        first,last=(observed[0],observed[-1]) if observed else (None,None)
        run=0
        if last:
            d=last
            while d in series and series[d] is not None:
                run+=1;d-=dt.timedelta(weeks=1)
        missing=0 if not last else sum(series.get(first+dt.timedelta(weeks=i)) is None for i in range((last-first).days//7+1))
        result.append(dict(jurisdiction=j,source_names=sorted(sources[j]),rows=len(series),first_completed=str(first) if first else None,
          last_completed=str(last) if last else None,lag_weeks=(issue_week-last).days//7 if last else None,
          explicit_nulls=sum(v is None for v in series.values()),missing_inside_observed_span=missing,
          consecutive_observed_weeks=run,reported_zero_rows=sum(v==0 for v in series.values()),
          two_week_target=str(last+dt.timedelta(weeks=2)) if last else None))
    firsts=[r["first_completed"] for r in result if r["first_completed"]]
    lasts=[r["last_completed"] for r in result if r["last_completed"]]
    latest_start=max(firsts,default=None); earliest_end=min(lasts,default=None)
    alias_review=[["CommonwealthOfNorthernMarianaIslands","NorthernMarianaIslands"],["California","SanDiego","LosAngelesCounty","SanFranciscoCounty"],["NewYork","NewYorkCity"]]
    return dict(input_sha256=sha,as_of=str(as_of),issue_week=str(issue_week),
      classification="single_snapshot_coverage_only_not_vintage_backtest",
      jurisdictions=len(result),rows=sum(r["rows"] for r in result),
      all_series_latest_start=latest_start,all_series_earliest_end=earliest_end,
      latest_start_jurisdictions=[r["jurisdiction"] for r in result if r["first_completed"]==latest_start],
      earliest_end_jurisdictions=[r["jurisdiction"] for r in result if r["last_completed"]==earliest_end],
      overlapping_span=bool(latest_start and earliest_end and latest_start<=earliest_end and len(firsts)==len(result)),
      geography_review_candidates=[g for g in alias_review if all(j in groups for j in g)],
      rows_by_jurisdiction=result)

if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("csv",type=pathlib.Path)
    p.add_argument("--as-of",required=True,type=dt.date.fromisoformat)
    p.add_argument("--sha256",required=True)
    p.add_argument("--output",required=True,type=pathlib.Path)
    args=p.parse_args()
    r=audit(args.csv,args.as_of,args.sha256)
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(r,indent=2)+"\n")
    print(json.dumps({k:v for k,v in r.items() if k!="rows_by_jurisdiction"},indent=2))
    for row in r["rows_by_jurisdiction"]:
        print(row["jurisdiction"],row["first_completed"],row["last_completed"],row["lag_weeks"],row["consecutive_observed_weeks"],row["missing_inside_observed_span"])
