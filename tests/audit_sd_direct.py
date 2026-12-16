"""Compare public San Diego Tableau disease-summary weekly counts to frozen inputs.
Read only the explicit date/count columns; do not archive the workbook or demographics.
"""
import csv,datetime as dt,hashlib,io,json,pathlib,tempfile,zipfile,xml.etree.ElementTree as ET
import requests
from tableauhyperapi import HyperProcess,Telemetry,Connection,CreateMode
OUT=pathlib.Path("sd-direct-evidence");OUT.mkdir(exist_ok=True)
URL="https://public.tableau.com/workbooks/MPX.twb"
def main():
    response=requests.get(URL,timeout=90);response.raise_for_status()
    raw=response.content
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
        mapping={}
        for name in z.namelist():
            if not name.endswith(".twb"):continue
            for ds in ET.fromstring(z.read(name)).iter("datasource"):
                caption=ds.get("caption") or ds.get("name","")
                for conn in ds.iter("connection"):
                    if conn.get("class")=="hyper":
                        mapping[pathlib.Path(conn.get("dbname","")).name]=caption
        candidates=[n for n in z.namelist() if n.endswith(".hyper") and (mapping.get(pathlib.Path(n).name,"").startswith("MPXV") or pathlib.Path(n).stem.startswith("MPXV"))]
        if len(candidates)!=1:raise ValueError("Expected one disease-summary extract; found "+str(len(candidates)))
        with tempfile.TemporaryDirectory() as tmp:
            p=pathlib.Path(tmp)/"summary.hyper";p.write_bytes(z.read(candidates[0]))
            with HyperProcess(Telemetry.DO_NOT_SEND_USAGE_DATA_TO_TABLEAU) as hp:
                with Connection(hp.endpoint,str(p),create_mode=CreateMode.NONE) as conn:
                    tables=conn.catalog.get_table_names("Extract")
                    if len(tables)!=1:raise ValueError("Unexpected table count")
                    table=tables[0]; cols=[str(c.name).strip('"') for c in conn.catalog.get_table_definition(table).columns]
                    date_col=next((c for c in ["Episode Week","Week Starting","Week Start","episode_week","week_starting","week_start","Date"] if c in cols),None)
                    count_col=next((c for c in ["Case Count","Cases","Count","case_count","cases","n","SUM(Number of Records)"] if c in cols),None)
                    if not date_col or not count_col:raise ValueError("Unrecognized explicit weekly columns: "+str(cols))
                    def ident(s):return '"'+s.replace('"','""')+'"'
                    records={}
                    for d,v in conn.execute_list_query(f"SELECT {ident(date_col)}, {ident(count_col)} FROM {table}"):
                        if d is None or v is None:continue
                        day=dt.date.fromisoformat(str(d)[:10])
                        week=day-dt.timedelta(days=(day.weekday()+1)%7)
                        if week in records:raise ValueError("Duplicate weekly summary date")
                        if int(v)!=v or v<0:raise ValueError("Invalid case count")
                        records[week]=int(v)
    with open("prior-audit/mpox_sd_weekly_basic.csv") as f:
        stored={dt.date.fromisoformat(r["date_week_start"][:10]):int(float(r["Cases"])) for r in csv.DictReader(f)}
    if not records:raise ValueError("No direct source rows")
    diffs=[dict(week=str(d),direct=records.get(d),stored=stored[d]) for d in sorted(stored) if records.get(d)!=stored[d]]
    summary=dict(source=URL,source_sha256=hashlib.sha256(raw).hexdigest(),latest_direct=str(max(records)),latest_stored=str(max(stored)),matches_frozen=not diffs and max(records)==max(stored),overlap=len(records.keys()&stored.keys()),mismatches=diffs,recent=[dict(week=str(d),direct=records[d],stored=stored.get(d)) for d in sorted(records)[-12:]])
    (OUT/"summary.json").write_text(json.dumps(summary,indent=2));print(json.dumps(summary))
if __name__=="__main__":main()
