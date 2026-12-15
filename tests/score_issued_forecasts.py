"""Score immutable as-issued, two-week forecasts only; no retrospective substitution."""
import datetime as dt, math, unittest
METHODS=("VAR_LASSO","AR_LASSO","NB_AR_LASSO","ARIMA","NAIVE")
def day(s): return dt.date.fromisoformat(s)
def score(issued, observations, as_of, versions):
    cutoff=day(as_of)
    issue_week=cutoff-dt.timedelta(days=(cutoff.weekday()+1)%7)
    weeks=[issue_week-dt.timedelta(weeks=i) for i in range(4,0,-1)]
    truth={}
    for row in observations:
        t=day(row["target"])
        if t not in weeks: continue
        if t in truth: raise ValueError("duplicate truth week")
        y=row["cases"]
        if not isinstance(y,(int,float)) or not math.isfinite(y) or y<0 or y%1: raise ValueError("invalid observation")
        truth[t]=y
    by_method={m:{} for m in METHODS}
    for r in issued:
        m=r.get("method")
        if m not in by_method or r.get("jurisdiction")!="SanDiego" or r.get("version")!=versions.get(m): continue
        if r.get("provenance")!="immutable_as_issued" or not r.get("snapshot_sha256") or not r.get("run_id"): continue
        if m not in versions: continue
        t,o,i=map(day,[r["target"],r["origin"],r["issued"]])
        if t not in truth or t-o!=dt.timedelta(days=14) or not o<=i<t:continue
        p=r["predicted"]
        if not isinstance(p,(float,int)) or not math.isfinite(p) or p<0:continue
        old=by_method[m].get(t)
        # Latest eligible issue, not latest model rerun. Ambiguous same-date output withheld.
        if old and i==old[0] and p!=old[1]: raise ValueError("conflicting same-day issued predictions")
        if not old or i>old[0]:by_method[m][t]=(i,p)
    common=set(truth)
    for m in METHODS:common &= set(by_method[m])
    metrics=[]
    for m in METHODS:
        paired=sorted(by_method[m])
        e=[by_method[m][t][1]-truth[t] for t in paired]
        ce=[by_method[m][t][1]-truth[t] for t in sorted(common)]
        metrics.append(dict(method=m,n=len(e),mae=sum(map(abs,e))/len(e) if e else None,
                            rmse=math.sqrt(sum(x*x for x in e)/len(e)) if e else None,
                            bias=sum(e)/len(e) if e else None,
                            comparable_n=len(common),comparable_mae=sum(map(abs,ce))/len(ce) if ce else None,
                            paired=[dict(target=str(t),observed=truth[t],predicted=by_method[m][t][1],issued=str(by_method[m][t][0])) for t in paired]))
    return dict(window=[str(t) for t in weeks],observed_weeks=len(truth),common_weeks=[str(t) for t in sorted(common)],metrics=metrics,
                status="verified" if len(common)==4 else "incomplete_as_issued_archive")
class Test(unittest.TestCase):
    def test_matching(self):
        truth=[{"target":"2026-11-29","cases":8}]
        versions={m:"ref" for m in METHODS}
        record=dict(method="NAIVE",jurisdiction="SanDiego",version="ref",provenance="immutable_as_issued",snapshot_sha256="abc",run_id="1",origin="2026-11-15",target="2026-11-29",issued="2026-11-20",predicted=14)
        rows=[record,dict(record,issued="2026-11-29",predicted=8),dict(record,provenance="retrospective",predicted=8)]
        result=score(rows,truth,"2026-12-14",versions)
        self.assertEqual(result["metrics"][-1]["mae"],6)
        self.assertEqual(result["metrics"][-1]["n"],1)
        self.assertEqual(result["common_weeks"],[])
    def test_no_data(self):
        result=score([],[],"2026-12-14",{})
        self.assertTrue(all(m["mae"] is None for m in result["metrics"]))
        self.assertEqual(result["window"],["2026-11-15","2026-11-22","2026-11-29","2026-12-06"])
    def test_conflict(self):
        r=dict(method="NAIVE",jurisdiction="SanDiego",version="ref",provenance="immutable_as_issued",snapshot_sha256="abc",run_id="1",origin="2026-11-15",target="2026-11-29",issued="2026-11-20",predicted=14)
        with self.assertRaises(ValueError):
            score([r,dict(r,predicted=7)],[{"target":"2026-11-29","cases":8}],"2026-12-14",{"NAIVE":"ref"})
if __name__=="__main__":unittest.main()
