"""Certify the exact frozen panel against independently collected source evidence.

A successful audit means the gate ran, not that the panel is publishable.
Do not silently substitute missing counts, drop predictors, or shift targets.
"""
import csv, datetime as dt, hashlib, json, pathlib
OUT=pathlib.Path("source-certification");OUT.mkdir(exist_ok=True)
def certify(manifest,panel,la,sd=None):
    start=dt.date.fromisoformat(manifest["start"])
    origin=dt.date.fromisoformat(manifest["origin"])
    target=dt.date.fromisoformat(manifest["target"])
    issue=dt.date.fromisoformat(manifest["issue_week"])
    if target!=origin+dt.timedelta(days=14):raise ValueError("Reference horizon mismatch")
    la_panel={r["date_week_start"]:int(r["Cases"]) for r in panel if r["Jurisdiction"]=="LA"}
    gaps=[r for r in la["mismatches"] if r["week"] in la_panel and r["direct"] is None]
    differences=[r for r in la["mismatches"] if r["week"] in la_panel and r["direct"] is not None]
    blockers=[]
    if gaps:blockers.append("LA source blanks are encoded as counts in the frozen panel; zero semantics unconfirmed")
    if differences:blockers.append("LA source values differ from frozen panel")
    if target<=issue or target<=dt.date.fromisoformat(manifest["latest"]["SanDiego"]):
        blockers.append("Reference target is not a future unobserved week")
    approved=["NewYorkCity","LA","Georgia","Illinois","NewJersey","SanDiego","Colorado","Massachusetts","Ohio","NewYork"]
    if manifest["cohort"]!=approved:raise ValueError("Unexpected cohort; only the approved Philadelphia exclusion is allowed")
    if sd is None or not sd.get("matches_frozen"):blockers.append("San Diego direct source vintage not reconciled")
    blockers.append("Report-week and episode-week comparability and prospective performance not certified")
    return dict(publishable=False,classification="diagnostic_only",cohort="approved_reduced_10",excluded_predictors=["Philadelphia"],panel_sha256=manifest["panel_sha256"],
                start=str(start),origin=str(origin),target=str(target),issue_week=str(issue),
                la_source_latest=la["latest_direct"],la_unconfirmed_panel_weeks=gaps,
                la_other_panel_differences=differences,blockers=blockers)
def main():
    root=pathlib.Path("locked-operational-data")
    m=json.loads((root/"manifest.json").read_text())
    p=root/"panel.csv"
    if hashlib.sha256(p.read_bytes()).hexdigest()!=m["panel_sha256"]:raise ValueError("Panel hash mismatch")
    with p.open() as f:rows=list(csv.DictReader(f))
    la=json.loads(pathlib.Path("la-direct-evidence/summary.json").read_text())
    sd_path=pathlib.Path("sd-direct-evidence/summary.json")
    sd=json.loads(sd_path.read_text()) if sd_path.exists() else None
    result=certify(m,rows,la,sd)
    # Preserve the original panel byte-for-byte. A separate corrected candidate
    # records uncertain LA source blanks without interpreting them as zero.
    uncertain={r["week"] for r in result["la_unconfirmed_panel_weeks"]}
    candidate=OUT/"source_reconciled_candidate.csv"
    with candidate.open("w",newline="") as h:
        w=csv.DictWriter(h,fieldnames=[*rows[0].keys(),"source_status"]);w.writeheader()
        for row in rows:
            if row["Jurisdiction"]=="LA" and row["date_week_start"] in uncertain:
                w.writerow({**row,"Cases":"","source_status":"unconfirmed_source_blank"})
            else:w.writerow({**row,"source_status":"unchanged_diagnostic_input"})
    result["candidate_sha256"]=hashlib.sha256(candidate.read_bytes()).hexdigest()
    result["candidate_unconfirmed_count"]=len(uncertain)
    result["candidate_model_ready"]=False
    (OUT/"status.json").write_text(json.dumps(result,indent=2))
    print(json.dumps(result))
    assert result["publishable"] is False
if __name__=="__main__":main()
