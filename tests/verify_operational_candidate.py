from playwright.sync_api import sync_playwright
import json, datetime as dt, os
from zoneinfo import ZoneInfo
PROD=os.getenv("BASELINE_URL","https://mpox.ili.resilienthub.org/")
STAGING=os.getenv("TARGET_URL","https://deploy-preview-58--resilienthub-forecasts.netlify.app/")
FEED="https://raw.githubusercontent.com/TheResilientCollective/Mpox_VAR_LASSO_Automate/operational/mpox-basic-output/staging-output/status.json"
def inspect(page,url):
    errors=[]
    page.on("pageerror",lambda e:errors.append(str(e)))
    page.goto(url,wait_until="domcontentloaded",timeout=60000)
    page.locator(".virus-card.card .card-title").first.wait_for(timeout=60000)
    page.wait_for_function("""() => {
      const g=document.querySelector('.virus-card.card .js-plotly-plot');
      return !!g?._fullLayout?.yaxis && !!g?.data?.length && !!window.usingdata;
    }""",timeout=60000)
    out=page.evaluate("""() => {
      const cards=[...document.querySelectorAll('.virus-card.card')], c=cards[0], g=c.querySelector('.js-plotly-plot'), box=c.getBoundingClientRect();
      const data=window.usingdata;
      return JSON.parse(JSON.stringify({titles:cards.map(c=>c.querySelector('.card-title').innerText),
        font:getComputedStyle(c).fontFamily,titleFont:getComputedStyle(c.querySelector('.card-title')).fontSize,
        width:Math.round(box.width),height:Math.round(box.height),axis:g._fullLayout.yaxis.showticklabels,
        ticks:c.querySelectorAll('.ytick').length,extra:document.querySelectorAll('.dashboard-main > section:not(.virus-cards-section) .unified-trend-chart').length,
        traces:g.data.map(t=>({name:t.name,x:Array.from(t.x||[]),y:Array.from(t.y||[]),dash:t.line?.dash,mode:t.mode})),
        forecasts:data.filter(d=>d.datatype==='forecast').map(d=>({disease:d.disease,date:d.date,value:d.value,method:d.method,forecast:d.forecast})),
        observed:data.filter(d=>d.datatype!=='forecast').map(d=>({disease:d.disease,date:d.date,value:d.value})).sort((a,b)=>(a.disease+a.date).localeCompare(b.disease+b.date)),
        overflow:document.documentElement.scrollWidth>innerWidth+2,
        footer:document.querySelector('.dashboard-footer')?.innerText||''}))
    }""")
    assert not errors,errors
    return out
with sync_playwright() as p:
    browser=p.chromium.launch(headless=True)
    for width,height in [(1440,1000),(390,844)]:
        old=browser.new_page(viewport={"width":width,"height":height})
        a=inspect(old,PROD);old.close()
        new=browser.new_page(viewport={"width":width,"height":height})
        b=inspect(new,STAGING)
        for k in ["titles","font","titleFont","width","axis","extra","observed"]:
            assert a[k]==b[k],(k,str(a[k])[:200],str(b[k])[:200])
        assert b["axis"] and b["ticks"]>0 and not b["extra"] and not b["overflow"],b
        feed=new.request.get(FEED).json()
        model=next(m for m in feed["models"] if m["method"]=="AR_LASSO" and m["status"]=="experimental")
        assert len(b["forecasts"])==1,b["forecasts"]
        f=b["forecasts"][0]
        assert f["disease"]=="San Diego" and f["method"].startswith("AR-LASSO (") and "experimental" in f["method"] and f["date"]==model["target"] and abs(f["value"]-model["predicted"])<1e-8,f
        assert set(f["forecast"])=={"median"},f
        assert feed["validation_status"]=="passed_existing_data_checks"
        if feed["target"]<=feed["as_of"]:assert "current-week estimate" in f["method"]
        assert a["height"]==b["height"]
        assert a["titles"]==b["titles"]
        assert any(any(isinstance(v,(float,int)) and abs(v-f["value"])<1e-7 for v in t["y"]) for t in b["traces"]),b["traces"]
        assert "Full VAR-LASSO withheld" in b["footer"]
        new.screenshot(path=f"mpox-corrected-{width}.png",full_page=True)
        print(json.dumps({"width":width,"observations":len(b["observed"]),"forecast":f,"original_card_height":a["height"],"corrected_card_height":b["height"],"axis":b["axis"],"traces":b["traces"]}))
        new.close()
    fail=browser.new_page(viewport={"width":390,"height":844})
    fail.route(FEED,lambda route:route.abort())
    out=inspect(fail,STAGING)
    assert out["forecasts"]==[],out["forecasts"]
    assert out["axis"] and out["ticks"]>0 and len(out["observed"])>0
    fail.close()
    invalid=browser.new_page(viewport={"width":390,"height":844})
    feed=invalid.request.get(FEED).json()
    feed["observations"][-1]["cases"]+=1
    invalid.route(FEED,lambda route:route.fulfill(json=feed,headers={"Access-Control-Allow-Origin":"*"}))
    out=inspect(invalid,STAGING)
    assert out["forecasts"]==[] and len(out["observed"])>0
    invalid.close()
    browser.close()
print("PASS: real corrected projection, original axis/layout, no fake CI, fail closed on unavailable feed.")
