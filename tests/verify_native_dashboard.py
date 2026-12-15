"""Native frontend parity; no production writes or simulated data."""
from playwright.sync_api import sync_playwright
import json
PROD="https://mpox.ili.resilienthub.org/"
STAGING="https://deploy-preview-57--resilienthub-forecasts.netlify.app/"
def inspect(browser,url,width,height,name):
    page=browser.new_page(viewport={"width":width,"height":height},device_scale_factor=1)
    errors=[]
    page.on("pageerror",lambda e:errors.append(str(e)))
    response=page.goto(url,wait_until="domcontentloaded",timeout=60000)
    assert response and response.ok,(url,response.status if response else None)
    page.locator(".virus-card.card:not(.mpox-model-card) .card-title").first.wait_for(state="visible",timeout=60000)
    page.locator(".dashboard-footer").wait_for(state="visible",timeout=30000)
    titles=page.locator(".virus-card.card:not(.mpox-model-card) .card-title").all_text_contents()
    details=page.evaluate("""() => {
        const cards=[...document.querySelectorAll('.virus-card.card:not(.mpox-model-card)')];
        return {cardCount:cards.length,cardFont:getComputedStyle(cards[0]).fontFamily,
          titleFont:getComputedStyle(cards[0].querySelector('.card-title')).fontSize,
          gridColumns:getComputedStyle(document.querySelector('.virus-cards-section')).gridTemplateColumns,
          viewport:window.innerWidth,overflow:document.documentElement.scrollWidth>window.innerWidth+2,
          forecastRows:(window.usingdata||[]).filter(d=>d.datatype==='forecast').length,
          observedRows:(window.usingdata||[]).filter(d=>d.datatype!=='forecast').length,
          pageTitle:document.title,footer:document.querySelector('.dashboard-footer').innerText.slice(0,450)};
    }""")
    page.screenshot(path=name+".png",full_page=True)
    print(json.dumps({"name":name,"titles":titles,"details":details,"errors":errors}))
    assert not errors,errors
    page.close()
    return titles,details
with sync_playwright() as p:
    browser=p.chromium.launch(headless=True)
    for width,height in [(1440,1000),(390,844)]:
        a,x=inspect(browser,PROD,width,height,"mpox-production-"+str(width))
        b,y=inspect(browser,STAGING,width,height,"mpox-staging-"+str(width))
        assert a==b,(a,b)
        for key in ["cardCount","cardFont","titleFont","gridColumns"]:
            assert x[key]==y[key],(key,x[key],y[key])
        assert y["forecastRows"]==0,y
        assert y["observedRows"]>0,y
        assert "reference forecast withheld" in y["footer"],y
        assert not y["overflow"],y
    browser.close()
print("PASS: native card parity, regional ordering, typography, responsive grid and staging forecast suppression.")
