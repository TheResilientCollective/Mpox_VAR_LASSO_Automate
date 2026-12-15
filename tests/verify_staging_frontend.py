import json, urllib.request
from playwright.sync_api import sync_playwright
PREVIEW="https://deploy-preview-57--resilienthub-forecasts.netlify.app/mpox-reference/"
FEED="https://raw.githubusercontent.com/TheResilientCollective/Mpox_VAR_LASSO_Automate/staging/mpox-output/staging-output/status.json"
with urllib.request.urlopen(FEED,timeout=30) as r:
    d=json.load(r)
assert d["stage"]=="staging" and d["publishable"] is False and d["observations"]
with sync_playwright() as p:
    browser=p.chromium.launch(headless=True)
    page=browser.new_page(viewport={"width":390,"height":844})
    errors=[]
    page.on("pageerror",lambda e:errors.append(str(e)))
    response=page.goto(PREVIEW,wait_until="domcontentloaded",timeout=60000)
    assert response and response.ok
    page.wait_for_function("document.querySelector('#status').textContent.includes('No public forecast is approved')",timeout=30000)
    assert page.locator("h1").inner_text()=="Mpox in San Diego"
    assert d["observations"][-1]["date"] in page.locator("#summary").inner_text()
    assert str(d["observations"][-1]["cases"]) in page.locator("#summary").inner_text()
    assert page.locator("#chart svg rect").count()==len(d["observations"])
    assert "Philadelphia" in page.locator("#coverage").inner_text()
    assert "No public forecast is approved" in page.locator("#status").inner_text()
    assert not errors,errors
    page.screenshot(path="staging-mobile.png",full_page=True)
    # Inject a known invalid retrospective forecast and ensure UI refuses it.
    bad=dict(d)
    bad["models"]=[{"method":"VAR_LASSO","status":"experimental","predicted":22,
         "origin":"2026-11-15","target":d["observations"][-1]["date"]}]
    page.route(FEED+"*",lambda route:route.fulfill(status=200,content_type="application/json",body=json.dumps(bad),headers={"access-control-allow-origin":"*"}))
    page.reload(wait_until="domcontentloaded")
    page.wait_for_function("document.querySelector('#models').textContent.includes('Unavailable')")
    assert "22.00" not in page.locator("#models").inner_text()
    page.unroute(FEED+"*")
    page.route(FEED+"*",lambda route:route.abort())
    page.reload(wait_until="domcontentloaded")
    page.wait_for_function("document.querySelector('#status').textContent.includes('Forecasts withheld')")
    assert "Unavailable" in page.locator("#models").inner_text()
    browser.close()
print("PASS: deployed frontend, real source manifest, observation chart, missing predictor, retrospective suppression, network failure")
