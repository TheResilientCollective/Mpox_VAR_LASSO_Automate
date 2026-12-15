"""Independent sklearn/statsmodels experiments, NOT exact BigVAR reproduction.
Retrospective revised-data evaluation; never call results an as-issued backtest.
Only aggregate metrics and current experimental estimates are printed.
"""
import datetime as dt, hashlib, io, json, os, urllib.request, warnings
import numpy as np
import pandas as pd
from sklearn.linear_model import Lasso, PoissonRegressor
from statsmodels.tsa.arima.model import ARIMA
from zoneinfo import ZoneInfo
warnings.filterwarnings("ignore", category=UserWarning)
PREDICTORS=["NewYorkCity","LA","Georgia","Illinois","NewJersey","SanDiego","Philadelphia","Colorado","Massachusetts","Ohio","NewYork"]
BASE="https://oss.resilientservice.mooo.com/resilentpublic/latest/pathogens/mpox/"
def fetch(path):
    with urllib.request.urlopen(BASE+path,timeout=45) as r:
        raw=r.read(15_000_001)
    assert len(raw)<=15_000_000
    return pd.read_csv(io.BytesIO(raw)), hashlib.sha256(raw).hexdigest()
def panel(d):
    d=d.copy()
    d["Jurisdiction"]=d.Jurisdiction.replace({"LosAngelesCounty":"LA","Los Angeles County":"LA"})
    d=d[d.Jurisdiction.isin(PREDICTORS)]
    d["date_week_start"]=pd.to_datetime(d.date_week_start)
    assert (d.date_week_start.dt.weekday==6).all()
    assert not d.duplicated(["date_week_start","Jurisdiction"]).any()
    d["Cases"]=pd.to_numeric(d.Cases,errors="raise")
    assert (d.Cases.dropna()>=0).all() and (d.Cases.dropna()%1==0).all()
    return d.pivot(index="date_week_start",columns="Jurisdiction",values="Cases").sort_index()
def lagmat(y,p):
    return np.array([y[i-p:i][::-1] for i in range(p,len(y))]),y[p:]
def lasso(y,p=8,alpha=.1):
    d=np.diff(y); x,z=lagmat(d,p)
    m=Lasso(alpha=alpha,max_iter=20000,tol=1e-7).fit(x,z)
    return y[-1]+m.predict(d[-p:][::-1].reshape(1,-1))[0]
def poisson(y,p=8):
    x,z=lagmat(y,p);m=PoissonRegressor(alpha=.1,max_iter=1000).fit(np.log1p(x),z)
    return m.predict(np.log1p(y[-p:][::-1].reshape(1,-1)))[0]
def arima(y):
    return ARIMA(y,order=(1,0,1),trend="c").fit().forecast(1)[0]
def two(y,fn):
    first=fn(y); return max(0,fn(np.r_[y,first]))
LOCAL={"persistence":lambda y:y[-1],"mean4":lambda y:np.mean(y[-4:]),
       "sklearn_ar_lasso":lambda y:two(y,lasso),"poisson_ar_ridge":lambda y:two(y,poisson),
       "fixed_arima101":lambda y:two(y,arima)}
def var_step(y,p=25,alpha=.1):
    d=np.diff(y,axis=0)
    x=np.array([d[i-p:i][::-1].ravel() for i in range(p,len(d))]); z=d[p:]
    nextx=d[-p:][::-1].ravel()[None,:]
    pred=np.array([Lasso(alpha=alpha,max_iter=20000,tol=1e-6).fit(x,z[:,j]).predict(nextx)[0]
        for j in range(z.shape[1])])
    return y[-1]+pred
def var2(y):
    return np.maximum(0,var_step(np.vstack((y,var_step(y)))))
def eval_panel(data,methods,start,end):
    rows=[]
    for i in range(53,len(data)):
        target=data.index[i]
        if not (pd.Timestamp(start)<=target<=pd.Timestamp(end)):continue
        # target i is exactly two weeks after origin i-2.
        tr=data.iloc[:i-1]
        assert target-tr.index[-1]==pd.Timedelta(days=14)
        assert tr.notna().all().all()
        actual=float(data.SanDiego.iloc[i]); weight=max(0,actual-float(data.SanDiego.iloc[i-1]))
        for name,fn in methods.items():
            p=float(fn(tr)); assert np.isfinite(p) and p>=0
            rows.append((target,name,actual,p,weight))
    return pd.DataFrame(rows,columns=["target","model","actual","prediction","weight"])
def report(r,label):
    results={}
    for name,g in r.groupby("model",sort=False):
        e=g.prediction-g.actual; w=g.weight
        results[name]={"n":len(g),"mae":round(abs(e).mean(),4),"rmse":round(np.sqrt((e**2).mean()),4),
          "bias":round(e.mean(),4),"slope_mae":round(np.average(abs(e),weights=w),4),
          "slope_rmse":round(np.sqrt(np.average(e**2,weights=w)),4),
          "slope_bias":round(np.average(e,weights=w),4)}
    print(json.dumps({"experiment":label,"metrics":results}),flush=True)
    return results
def local_methods():
    return {k:lambda tr,f=f:f(tr.SanDiego.to_numpy(float)) for k,f in LOCAL.items()}
def var_method(cols):
    return lambda tr:var2(tr[cols].to_numpy(float))[cols.index("SanDiego")]
def main():
    paper=pd.read_excel("Paper/data_mpox.xlsx")
    hist=panel(paper[paper.Year>=2023])[PREDICTORS]
    assert hist.shape==(98,11) and hist.notna().all().all()
    assert list(zip(hist.iloc[:52].sum(),hist.iloc[52:].sum()))==[(198,392),(120,202),(90,70),(145,77),(37,80),(59,77),(9,46),(15,107),(24,46),(28,45),(43,46)]
    local,sds=fetch("california/mpox_sd_weekly_basic.csv")
    aggregate,ags=fetch("aggregated/mpox_aggregated.csv")
    local=panel(local)[["SanDiego"]].loc["2023-01-08":]
    issue=pd.Timestamp(dt.datetime.now(ZoneInfo("America/Los_Angeles")).date())
    issue=issue-pd.Timedelta(days=(issue.weekday()+1)%7)
    local=local[local.index<issue]
    assert local.notna().all().all()
    assert local.index.equals(pd.date_range(local.index[0],local.index[-1],freq="7D"))
    assert local.loc[hist.index,"SanDiego"].equals(hist.SanDiego.astype(local.SanDiego.dtype))
    agg=panel(aggregate)
    metrics={}
    cohorts={"var11":PREDICTORS,"var10_no_phl":[j for j in PREDICTORS if j!="Philadelphia"],
             "var9_no_phl_la":[j for j in PREDICTORS if j not in ["Philadelphia","LA"]],
             "var10_no_il":[j for j in PREDICTORS if j!="Illinois"]}
    methods=local_methods()|{k:var_method(v) for k,v in cohorts.items()}
    metrics["paper_dates_independent"]=report(eval_panel(hist,methods,"2024-01-01","2024-11-17"),"paper_dates_independent")
    metrics["local_2025_26"]=report(eval_panel(local,local_methods(),"2025-01-01",local.index[-1]),"local_2025_26_revised_data")
    metrics["local_2026"]=report(eval_panel(local,local_methods(),"2026-01-01",local.index[-1]),"local_2026_revised_data")
    # Deliberate mixed-source sensitivity experiment, not research reference.
    # Use original workbook through its cutoff, then adjusted operational counts.
    shadow=hist[cohorts["var9_no_phl_la"]].combine_first(agg[cohorts["var9_no_phl_la"]])
    shadow=shadow.reindex(local.index)
    shadow["SanDiego"]=local.SanDiego
    if shadow.notna().all().all():
        sm=local_methods()|{"var9_mixed_source":var_method(cohorts["var9_no_phl_la"])}
        metrics["mixed_2025_26"]=report(eval_panel(shadow,sm,"2025-01-01",shadow.index[-1]),"mixed_2025_26_revised_data")
        metrics["mixed_2026"]=report(eval_panel(shadow,sm,"2026-01-01",shadow.index[-1]),"mixed_2026_revised_data")
    else: sm=local_methods(); print("Mixed series withheld; incomplete calendar.")
    target=local.index[-1]+pd.Timedelta(days=14)
    current={k:round(float(fn(shadow if k=="var9_mixed_source" else local)),5) for k,fn in sm.items()}
    result={"status":"experimental_not_publishable","as_of":str(dt.datetime.now(ZoneInfo("America/Los_Angeles")).date()),
      "origin":str(local.index[-1].date()),"target":str(target.date()),"target_relation":"current_or_past_week" if target<=issue else "future_week",
      "source_sha256":{"sd":sds,"aggregate":ags},"current_independent_estimates":current,"metrics":metrics,
      "limitations":["Independent algorithms; not identical to BigVAR, negative binomial or auto.arima.",
        "Retrospective revised-data scoring, not as-issued reporting vintage.",
        "Reduced VAR excludes Philadelphia and LA and mixes historical research with adjusted surveillance counts."]}
    print(json.dumps(result),flush=True)
    with open("independent-results.json","w") as f:json.dump(result,f,indent=2)
if __name__=="__main__":main()
