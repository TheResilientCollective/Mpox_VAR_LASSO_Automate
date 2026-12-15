"""Mpox-only shadow transformation. Do not import or modify shared Dagster code.
Maintain report-week counts, current-year YTD, and prior-year YTD as separate
products. Never present a prior-year field under its source row's year.
"""
import csv, datetime as dt, hashlib, io, json, pathlib, urllib.request
from decimal import Decimal
from collections import Counter
from openpyxl import load_workbook

URL="https://oss.resilientservice.mooo.com/resilentpublic/pathogens/cdc/nndss/raw/mpox/mpox_raw.csv"
MAP={"NEW YORK CITY":"NewYorkCity","NEW YORK":"NewYork","NEW YORK (EXCLUDING NEW YORK CITY)":"NewYork","GEORGIA":"Georgia","ILLINOIS":"Illinois","NEW JERSEY":"NewJersey","COLORADO":"Colorado","MASSACHUSETTS":"Massachusetts","OHIO":"Ohio"}
def decode(value,flag):
    flag=(flag or "").strip()
    s=str(value or "").strip()
    if s in ("","NA","NaN"):n=None
    else:
        try:
            x=Decimal(s)
            n=int(x) if x.is_finite() and x>=0 and x==x.to_integral_value() else None
        except (ArithmeticError,ValueError):n=None
    if flag=="-" and n in (0,None) and s in ("","0","0.0","NA","NaN"):return 0
    if flag=="":return n
    return None

def week_start(y,w):
    jan=dt.date(y,1,4)
    start=jan-dt.timedelta(days=(jan.weekday()+1)%7)
    d=start+dt.timedelta(weeks=w-1)
    nxt=dt.date(y+1,1,4);nxt-=dt.timedelta(days=(nxt.weekday()+1)%7)
    if w<1 or d>=nxt:raise ValueError("Invalid MMWR week")
    return d

def transform(rows):
    out={}
    for r in rows:
        j=MAP.get(r.get("states","").strip().upper())
        if not j:continue
        y,w=int(r["year"]),int(r["week"])
        date=week_start(y,w)
        for field,product,ref in (("m1","reported_week",y),("m3","current_year_ytd",y),("m4","prior_year_ytd",y-1)):
            try:reference_date=week_start(ref,w)
            except ValueError:
                # A week 53 source row cannot represent week 53 in a 52-week prior year.
                continue
            key=(product,j,ref,w)
            if key in out:raise ValueError("Duplicate "+str(key))
            out[key]={"product":product,"jurisdiction":j,"reference_year":ref,"mmwr_week":w,
              "date_week_start":str(reference_date),"source_year":y,"source_week_start":str(date),
              "raw_value":r.get(field),"flag":r.get(field+"_flag"),"value":decode(r.get(field),r.get(field+"_flag"))}
    for (product,j,y,w),r in list(out.items()):
        if product=="reported_week":continue
        prev=out.get((product,j,y,w-1))
        prior=0 if w==1 else (prev["value"] if prev else None)
        current=r["value"]
        # A net change may be negative. Preserve it, never clamp or redistribute.
        r["net_weekly_change"]=None if current is None or prior is None else current-prior
    return list(out.values())

def self_test():
    def row(y,w,m1,m3,m4,flag=""):
        return dict(states="GEORGIA",year=y,week=w,m1=m1,m3=m3,m4=m4,m1_flag=flag,m3_flag="",m4_flag="")
    rows=transform([row(2025,1,"3","3","11"),row(2025,2,"2","5","15"),row(2025,4,"","4","19","U"),row(2025,5,"1","3","18")])
    q={(r["product"],r["mmwr_week"]):r for r in rows}
    assert q["prior_year_ytd",2]["reference_year"]==2024
    assert q["prior_year_ytd",2]["net_weekly_change"]==4
    assert q["current_year_ytd",2]["net_weekly_change"]==2
    assert q["reported_week",4]["value"] is None
    assert q["current_year_ytd",4]["net_weekly_change"] is None
    assert q["current_year_ytd",5]["net_weekly_change"]==-1
    assert decode("2","-") is None and decode("","-")==0 and decode("0","U") is None
    assert decode("bad","-") is None and decode("1.5","")==None
    try:transform([row(2025,1,"3","3","11")]*2)
    except ValueError:pass
    else:raise AssertionError("Duplicate accepted")
    print("PASS: year alignment, flags, gaps, signed corrections, duplicate rejection")
def main():
    self_test()
    dest=pathlib.Path("cdc-mpox-shadow");dest.mkdir(exist_ok=True)
    with urllib.request.urlopen(URL,timeout=60) as r:
        raw=r.read(25_000_001);modified=r.headers.get("Last-Modified")
    if len(raw)>25_000_000:raise ValueError("oversize input")
    (dest/"raw.csv").write_bytes(raw)
    rows=transform(csv.DictReader(io.StringIO(raw.decode("utf-8-sig"))))
    fields=["product","jurisdiction","reference_year","mmwr_week","date_week_start","source_year","source_week_start","raw_value","flag","value","net_weekly_change"]
    with (dest/"separate_products.csv").open("w") as f:
        w=csv.DictWriter(f,fieldnames=fields);w.writeheader();w.writerows(rows)
    wb=load_workbook("Paper/data_mpox.xlsx",read_only=True,data_only=True)
    it=wb.active.values;head=next(it);hist={}
    for row in it:
        r=dict(zip(head,row))
        if r.get("Year",0)>=2023:hist[(r["Jurisdiction"],str(r["date_week_start"])[:10])]=r["Cases"]
    summary=[]
    for product in ("reported_week","current_year_ytd","prior_year_ytd"):
        for j in sorted(set(MAP.values())):
            a=[r for r in rows if r["product"]==product and r["jurisdiction"]==j]
            field="value" if product=="reported_week" else "net_weekly_change"
            usable=[r for r in a if r.get(field) is not None]
            overlap=[r for r in usable if (j,r["date_week_start"]) in hist]
            # Directly quantify wrong-year versus aligned prior-year net changes against paper.
            wrong=[r for r in usable if (j,r["source_week_start"]) in hist]
            item=dict(product=product,jurisdiction=j,rows=len(a),usable=len(usable),
                missing=len(a)-len(usable),negative=sum(r[field]<0 for r in usable),
                overlap=len(overlap),equal=sum(r[field]==hist[j,r["date_week_start"]] for r in overlap),
                wrong_year_overlap=len(wrong),wrong_year_equal=sum(r[field]==hist[j,r["source_week_start"]] for r in wrong))
            print(json.dumps(item));summary.append(item)
    (dest/"audit.json").write_text(json.dumps(dict(publishable=False,source=URL,sha256=hashlib.sha256(raw).hexdigest(),modified=modified,summary=summary),indent=2))
    print("Shadow only: no corrected incidence or production forecast emitted.")
if __name__=="__main__":main()
