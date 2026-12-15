"""One-shot metadata audit. No mutations, secret logging or cross-host credentials."""
import json, os, re, urllib.request, urllib.error, urllib.parse, hashlib
HOST="https://sims.resilientservice.mooo.com"
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*a,**kw): return None
opener=urllib.request.build_opener(NoRedirect())
url=os.getenv("EXISTING_SIMS_URL","").rstrip("/")
key=os.getenv("EXISTING_SIMS_KEY","")
headers={"Accept":"application/json"}
if key and url==HOST: headers["Authorization"]="ApiKey "+key
print(json.dumps({"audit":"mpox_native_readonly","paired_institutional_credential":bool("Authorization" in headers)}),flush=True)
def get(path):
    if not path.startswith("/api/v1/"):raise ValueError("outside API")
    try:
        with opener.open(urllib.request.Request(HOST+path,headers=headers),timeout=20) as r:
            return json.loads(r.read(12_000_000))
    except urllib.error.HTTPError as e:
        print(json.dumps({"path":path,"http":e.code}),flush=True)
    except Exception as e:
        print(json.dumps({"path":path,"error":type(e).__name__}),flush=True)
    return None
def items(d):
    return d if isinstance(d,list) else (d.get("results",[]) if isinstance(d,dict) else [])
def file_meta(d):
    if not isinstance(d,dict):return []
    return [{"name":str(k),"type":v.get("type") if isinstance(v,dict) else None,"provider":v.get("provider") if isinstance(v,dict) else None} for k,v in d.items()]
d=get("/api/v1/simulators/")
sims=[x for x in items(d) if isinstance(x,dict) and re.search("mpox|monkeypox",str(x.get("name","")),re.I)]
print(json.dumps({"mpox_simulators":[{k:x.get(k) for k in ("id","name","version","task_status")} for x in sims]}),flush=True)
for sim in sims:
    sid=sim.get("id")
    if not isinstance(sid,int):continue
    p=f"/api/v1/simulators/{sid}/"
    detail=get(p)
    if detail:
        print(json.dumps({"simulator":sid,"execution_command":detail.get("execution_command"),"code_files":file_meta(detail.get("code_files"))}),flush=True)
    cfg=get(p+"configurations/49/")
    if isinstance(cfg,dict) and cfg.get("id")==49:
        print(json.dumps({"configuration":49,"simulator":sid,"files":file_meta(cfg.get("content"))}),flush=True)
    for rid in (205,305):
        run=get(p+f"runs/{rid}/")
        if not isinstance(run,dict) or run.get("id")!=rid:continue
        summary=run.get("summary") or {}
        print(json.dumps({"simulator":sid,"run":rid,"status":run.get("task_status"),"config":run.get("config"),"started":run.get("started_at"),"completed":run.get("completed_at"),"summary_keys":list(summary) if isinstance(summary,dict) else [],"files":file_meta(run.get("output_files"))}),flush=True)
print("MPX_READ_ONLY_AUDIT_DONE",flush=True)
