"""Research-only, explicitly reviewed CNMI identity crosswalk.

Preserve every input row and its raw label; refuse any overlapping canonical keys.
Do not rewrite any production storage or resolve unknowns into zeros.
"""
import csv, datetime as dt, hashlib, json, pathlib, re
OLD="NorthernMarianaIslands"
NEW="CommonwealthOfNorthernMarianaIslands"
def epiweek(y,w):
    jan4=dt.date(int(y),1,4)
    first=jan4-dt.timedelta(days=(jan4.weekday()+1)%7)
    return (first+dt.timedelta(weeks=int(w)-1)).isoformat()
def norm(s):return re.sub(r"[^a-z]","",s.lower())
def canonicalize(rows,source):
    aliases={norm(OLD):OLD,norm(NEW):NEW}
    evidence={OLD:set(),NEW:set()}
    for r in source:
        n=norm(r.get("location1") or "")
        if n in aliases:
            j=aliases[n]
            if norm(r.get("states",""))!=n:raise ValueError("CDC identity mismatch")
            d=epiweek(r["year"],r["week"])
            if d in evidence[j]:raise ValueError("Duplicate CDC alias-week")
            evidence[j].add(d)
    assert evidence[OLD] and evidence[NEW]
    assert not evidence[OLD]&evidence[NEW]
    assert dt.date.fromisoformat(max(evidence[OLD]))+dt.timedelta(weeks=1)==dt.date.fromisoformat(min(evidence[NEW]))
    actual={j:{r["date_week_start"] for r in rows if r["Jurisdiction"]==j} for j in (OLD,NEW)}
    # Require every operational alias row to be supported by the source identity.
    for j in (OLD,NEW):
        assert actual[j] and actual[j]<=evidence[j],(j,actual[j]-evidence[j])
        assert all(r.get("source_name")=="cdc" for r in rows if r["Jurisdiction"]==j)
    out=[]
    keys=set()
    for r in rows:
        j=r["Jurisdiction"]
        canonical=NEW if j==OLD else j
        k=(canonical,r["date_week_start"])
        if k in keys:raise ValueError(f"Conflicting canonical key: {k}")
        keys.add(k)
        out.append({**r,"raw_jurisdiction":j,"Jurisdiction":canonical})
    assert len(out)==len(rows)
    assert all(a["Cases"]==b["Cases"] and a["date_week_start"]==b["date_week_start"] for a,b in zip(rows,out))
    return out,evidence
if __name__=="__main__":
    base=pathlib.Path("research-results")
    src=base/"cdc/notification_rows.json"
    meta=json.loads((base/"cdc/manifest.json").read_text())
    assert hashlib.sha256(src.read_bytes()).hexdigest()==meta["sha256"]
    agg=pathlib.Path("evidence/corrected_aggregate.csv")
    assert hashlib.sha256(agg.read_bytes()).hexdigest()==json.loads(pathlib.Path("evidence/evidence.json").read_text())["corrected_aggregate_sha256"]
    with agg.open(newline="") as f:rows=list(csv.DictReader(f))
    out,ev=canonicalize(rows,json.loads(src.read_text()))
    dst=base/"identity-review";dst.mkdir(exist_ok=True)
    p=dst/"canonical_candidate.csv"
    with p.open("w",newline="") as f:
        w=csv.DictWriter(f,fieldnames=list(out[0]));w.writeheader();w.writerows(out)
    groups={}
    for r in out:
        if r["Cases"] not in ("","NA","NaN"):
            groups.setdefault(r["Jurisdiction"],[]).append(r["date_week_start"])
    report={"classification":"research_only_no_production_change","input_rows":len(rows),"output_rows":len(out),"original_labels":len({r["Jurisdiction"] for r in rows}),"canonical_labels":len(groups),"counts_preserved":True,"alias_source_weeks":{k:len(v) for k,v in ev.items()},"common_first":max(min(v) for v in groups.values()),"common_last":min(max(v) for v in groups.values()),"output_sha256":hashlib.sha256(p.read_bytes()).hexdigest(),"mapping":{OLD:NEW},"source_authority":"CDC NNDSS reporting-area documentation; https://wonder.cdc.gov/wonder/help/nndss.html","warning":"Source row presence is not proof of surveillance completeness. Geography only; no case semantics changed."}
    (dst/"report.json").write_text(json.dumps(report,indent=2))
    print(json.dumps(report,indent=2))
