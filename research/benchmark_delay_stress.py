"""Development-only synthetic delay stress test, fixed common target grid.

No real historical data vintages, no nowcast claims. All values from a later
snapshot, and deliberately imposed observation availability. Do not use the
reserved dates >= 2026-09-06. No tuning on evaluation targets.
"""
import csv, datetime as dt, hashlib, json, math, pathlib
from collections import defaultdict
import numpy as np
from sklearn.linear_model import PoissonRegressor
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import StandardScaler

W=dt.timedelta(weeks=1)
COHORT=["NewYorkCity","LosAngelesCounty","Georgia","Illinois","NewJersey","SanDiego","Colorado","Massachusetts","Ohio","NewYork"]
SD="SanDiego"
END=dt.date(2026,8,30)
ALPHA=1.0
OFFSETS=(0,1,3,7)
def main():
    src=pathlib.Path("evidence/corrected_aggregate.csv")
    meta=json.loads(pathlib.Path("evidence/evidence.json").read_text())
    assert hashlib.sha256(src.read_bytes()).hexdigest()==meta["corrected_aggregate_sha256"]
    x=defaultdict(dict)
    with src.open(newline="") as f:
        for r in csv.DictReader(f):
            j=r["Jurisdiction"];d=dt.date.fromisoformat(r["date_week_start"])
            if j not in COHORT or d>END:continue
            assert d not in x[j]
            val=float(r["Cases"]);assert math.isfinite(val) and val>=0 and val.is_integer()
            x[j][d]=val
    first=max(min(x[j]) for j in COHORT)
    dates=[first+i*W for i in range((END-first).days//7+1)]
    targets=dates[54:] # R origin indices 53..n-2, target index 55..n
    assert len(targets)==86
    scenarios={f"uniform_{n}":{j:n for j in COHORT} for n in (1,2,3)}
    scenarios["mixed"]={j:1 if j==SD else 3 if j=="LosAngelesCounty" else 2 for j in COHORT}
    rows=[]
    for scenario,lag in scenarios.items():
        def features(issue,areas):
            vals=[]
            for j in areas:
                for offset in OFFSETS:
                    d=issue-(lag[j]+offset)*W
                    if d not in x[j]:return None
                    assert d<issue
                    vals.append(math.log1p(x[j][d]))
            return vals
        for target in targets:
            issue=target-W
            latest=issue-lag[SD]*W
            actual=x[SD][target]
            def add(model,pred,train_n=None):
                rows.append(dict(scenario=scenario,model=model,issue=str(issue),target=str(target),horizon_issue_weeks=1,
                    local_last_observation=str(latest),predicted=pred,actual=actual,train_n=train_n))
            add("persistence",x[SD].get(latest))
            prev=[x[SD].get(latest-i*W) for i in range(4)]
            add("mean4",sum(prev)/4 if None not in prev else None)
            for name,areas,begin in (("poisson_local_common",[SD],first),("poisson_local_long",[SD],min(x[SD])),("poisson_cross_common",COHORT,first)):
                # Labels are known by current issue under the stipulated local delay.
                # Historical features must themselves meet the same scenario cutoff.
                X=[];y=[]
                for n in range(max(0,(latest-begin).days//7+1)):
                    t=begin+n*W
                    if t not in x[SD]:continue
                    hist_issue=t-W
                    f=features(hist_issue,areas)
                    if f is None:continue
                    # Keep training feature history inside the declared window.
                    if any(hist_issue-(lag[j]+max(OFFSETS))*W<begin for j in areas):continue
                    assert t<=latest<issue<target
                    X.append(f);y.append(x[SD][t])
                f=features(issue,areas)
                pred=None
                if len(y)>=26 and f is not None:
                    if sum(y)==0:pred=0.0
                    else:
                        mod=make_pipeline(StandardScaler(),PoissonRegressor(alpha=ALPHA,max_iter=500,tol=1e-8))
                        mod.fit(np.asarray(X),np.asarray(y))
                        pred=float(mod.predict([f])[0])
                    assert math.isfinite(pred) and pred>=0
                add(name,pred,len(y))
    dst=pathlib.Path("research-results/delay-stress");dst.mkdir(parents=True,exist_ok=True)
    with (dst/"predictions.csv").open("w",newline="") as f:
        w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)
    results=[]
    for scenario in scenarios:
        sub=[r for r in rows if r["scenario"]==scenario]
        names=sorted({r["model"] for r in sub})
        matched=set.intersection(*[{r["target"] for r in sub if r["model"]==m and r["predicted"] is not None} for m in names])
        for m in names:
            available=[r for r in sub if r["model"]==m and r["predicted"] is not None]
            e=np.array([r["predicted"]-r["actual"] for r in available if r["target"] in matched])
            results.append(dict(scenario=scenario,model=m,requested=len(targets),available=len(available),matched=len(e),
                MAE=float(np.mean(np.abs(e))) if len(e) else None,RMSE=float(np.sqrt(np.mean(e**2))) if len(e) else None,
                bias=float(np.mean(e)) if len(e) else None))
    with (dst/"metrics.csv").open("w",newline="") as f:
        w=csv.DictWriter(f,fieldnames=list(results[0]));w.writeheader();w.writerows(results)
    (dst/"protocol.json").write_text(json.dumps(dict(classification="same-snapshot synthetic availability stress test; not true as-issued",
        input_sha256=meta["corrected_aggregate_sha256"],scenarios=scenarios,cohort=COHORT,alpha=ALPHA,offsets=OFFSETS,
        first_target=str(targets[0]),last_target=str(targets[-1]),holdout_excluded="2026-09-06 onward",
        model="fixed penalized Poisson conditional mean, log1p lagged counts, no tuning or intervals",
        limitations="Simulated uniform/mixed availability, not estimated reporting delays; later revised data may leak historical information; no onset reconstruction."),indent=2))
    for r in results:print(r)
if __name__=="__main__":main()
