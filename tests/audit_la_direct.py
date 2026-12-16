"""Read-only direct LA source check using pinned production query.
No credentials, S3 writes or fabricated zero rows. Compare to the archived audit vintage.
"""
import csv,datetime as dt,hashlib,json,pathlib,requests
OUT=pathlib.Path("la-direct-evidence");OUT.mkdir(exist_ok=True)
def main():
    base_url = "https://wabi-us-gov-iowa-api.analysis.usgovcloudapi.net/public/reports/querydata?synchronous=true"
    resource_key= "4b92a22d-c5c1-4980-aa08-3f219122e6aa"
    headers = {
        "Content-Type":"application/json, text/plain"
               ,"x-powerbi-resourcekey":resource_key}

    payload = {"version":"1.0.0","queries":[{"Query":{"Commands":[{"SemanticQueryDataShapeCommand":{"Query":{"Version":2,"From":[{"Name":"_","Entity":"_measures","Type":0},{"Name":"r","Entity":"RollingAvgs","Type":0},{"Name":"d","Entity":"Dates","Type":0},{"Name":"_1","Entity":"_titles","Type":0},{"Name":"p","Entity":"Param - MWD","Type":0}],"Select":[{"Measure":{"Expression":{"SourceRef":{"Source":"_"}},"Property":"n"},"Name":"_measures.n","NativeReferenceName":"Case Count"},{"Measure":{"Expression":{"SourceRef":{"Source":"_"}},"Property":"epi_curve_note"},"Name":"_measures.epi_curve_note","NativeReferenceName":"Note"},{"Measure":{"Expression":{"SourceRef":{"Source":"r"}},"Property":"rollingavg_table"},"Name":"RollingAvgs.rollingavg_table","NativeReferenceName":"7-Day Average"},{"Column":{"Expression":{"SourceRef":{"Source":"d"}},"Property":"week_start_dt"},"Name":"Dates.week_start_dt","NativeReferenceName":"Episode Week"},{"Measure":{"Expression":{"SourceRef":{"Source":"_"}},"Property":"epi_curve_text_color"},"Name":"_measures.epi_curve_text_color"},{"Measure":{"Expression":{"SourceRef":{"Source":"_"}},"Property":"epi_curve_text_avg_color"},"Name":"_measures.epi_curve_text_avg_color"},{"Measure":{"Expression":{"SourceRef":{"Source":"_1"}},"Property":"epi_curve_title"},"Name":"_titles.epi_curve_title"}],"Where":[{"Condition":{"In":{"Expressions":[{"Column":{"Expression":{"SourceRef":{"Source":"p"}},"Property":"Fields"}}],"Values":[[{"Literal":{"Value":"'''Dates''[week_start_dt]'"}}]]}}}]},"Binding":{"Primary":{"Groupings":[{"Projections":[0,1,2,3,4,5],"Subtotal":1}]},"Projections":[6],"DataReduction":{"DataVolume":3,"Primary":{"Window":{"Count":500}}},"SuppressedJoinPredicates":[4,5],"Version":1},"ExecutionMetricsKind":1}}]},"CacheKey":"{\"Commands\":[{\"SemanticQueryDataShapeCommand\":{\"Query\":{\"Version\":2,\"From\":[{\"Name\":\"_\",\"Entity\":\"_measures\",\"Type\":0},{\"Name\":\"r\",\"Entity\":\"RollingAvgs\",\"Type\":0},{\"Name\":\"d\",\"Entity\":\"Dates\",\"Type\":0},{\"Name\":\"_1\",\"Entity\":\"_titles\",\"Type\":0},{\"Name\":\"p\",\"Entity\":\"Param - MWD\",\"Type\":0}],\"Select\":[{\"Measure\":{\"Expression\":{\"SourceRef\":{\"Source\":\"_\"}},\"Property\":\"n\"},\"Name\":\"_measures.n\",\"NativeReferenceName\":\"Case Count\"},{\"Measure\":{\"Expression\":{\"SourceRef\":{\"Source\":\"_\"}},\"Property\":\"epi_curve_note\"},\"Name\":\"_measures.epi_curve_note\",\"NativeReferenceName\":\"Note\"},{\"Measure\":{\"Expression\":{\"SourceRef\":{\"Source\":\"r\"}},\"Property\":\"rollingavg_table\"},\"Name\":\"RollingAvgs.rollingavg_table\",\"NativeReferenceName\":\"7-Day Average\"},{\"Column\":{\"Expression\":{\"SourceRef\":{\"Source\":\"d\"}},\"Property\":\"week_start_dt\"},\"Name\":\"Dates.week_start_dt\",\"NativeReferenceName\":\"Episode Week\"},{\"Measure\":{\"Expression\":{\"SourceRef\":{\"Source\":\"_\"}},\"Property\":\"epi_curve_text_color\"},\"Name\":\"_measures.epi_curve_text_color\"},{\"Measure\":{\"Expression\":{\"SourceRef\":{\"Source\":\"_\"}},\"Property\":\"epi_curve_text_avg_color\"},\"Name\":\"_measures.epi_curve_text_avg_color\"},{\"Measure\":{\"Expression\":{\"SourceRef\":{\"Source\":\"_1\"}},\"Property\":\"epi_curve_title\"},\"Name\":\"_titles.epi_curve_title\"}],\"Where\":[{\"Condition\":{\"In\":{\"Expressions\":[{\"Column\":{\"Expression\":{\"SourceRef\":{\"Source\":\"p\"}},\"Property\":\"Fields\"}}],\"Values\":[[{\"Literal\":{\"Value\":\"'''Dates''[week_start_dt]'\"}}]]}}}]},\"Binding\":{\"Primary\":{\"Groupings\":[{\"Projections\":[0,1,2,3,4,5],\"Subtotal\":1}]},\"Projections\":[6],\"DataReduction\":{\"DataVolume\":3,\"Primary\":{\"Window\":{\"Count\":500}}},\"SuppressedJoinPredicates\":[4,5],\"Version\":1},\"ExecutionMetricsKind\":1}}]}","QueryId":"","ApplicationContext":{"DatasetId":"ef8eaa57-8505-48f9-98db-97efa77f32b3","Sources":[{"ReportId":"b2460244-f012-444e-9c95-81d48968da32","VisualId":"11bd57ce0058a8dc517c"}]}}],"cancelQueries":[],"modelId":797078}

    response = requests.post(
         base_url,
        headers=headers,
        json=payload,
         timeout=60,
    )
    response.raise_for_status()
    data = response.json()
    raw=response.content
    (OUT/"powerbi.json").write_bytes(raw)
    rows=data["results"][0]["result"]["data"]["dsr"]["DS"][0]["PH"][1]["DM1"]
    records={}
    for row in rows:
        c=row.get("C",[])
        if not c or not isinstance(c[0],int):continue
        d=dt.datetime.fromtimestamp(c[0]/1000,dt.timezone.utc).date()
        week=d-dt.timedelta(days=(d.weekday()+1)%7)
        v=c[1] if len(c)>=2 else None
        if v is not None and (not isinstance(v,(int,float)) or v<0 or int(v)!=v):raise ValueError("Invalid source count")
        if week in records:raise ValueError("Duplicate direct source week")
        records[week]=v
    if not records:raise ValueError("Empty direct response")
    with open("prior-audit/mpox_la_weekly_basic.csv") as f:
        stored={dt.date.fromisoformat(r["date_week_start"][:10]):float(r["Cases"]) for r in csv.DictReader(f)}
    recent=[dict(week=str(d),direct=v,stored=stored.get(d)) for d,v in sorted(records.items())[-12:]]
    summary=dict(source_sha256=hashlib.sha256(raw).hexdigest(),latest_direct=str(max(d for d,v in records.items() if v is not None)),latest_stored=str(max(stored)),recent=recent,overlap=len(records.keys()&stored.keys()),mismatches=[dict(week=str(d),direct=records[d],stored=stored[d]) for d in sorted(records.keys()&stored.keys()) if records[d]!=stored[d]])
    (OUT/"summary.json").write_text(json.dumps(summary,indent=2))
    print(json.dumps(summary))
if __name__=="__main__":main()
