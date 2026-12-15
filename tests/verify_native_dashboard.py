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
    page.wait_for_function("""() => {const g=document.querySelector('.virus-card.card .js-plotly-plot');return !!g?._fullLayout?.yaxis && !!g?.data?.length;}""",timeout=60000)
    page.evaluate("document.fonts.ready")
    titles=page.locator(".virus-card.card:not(.mpox-model-card) .card-title").all_text_contents()
    details=page.evaluate("""() => {
        const cards=[...document.querySelectorAll('.virus-card.card:not(.mpox-model-card)')];
        const first=cards[0], g=first.querySelector(".js-plotly-plot"), box=first.getBoundingClientRect();
        return {chartCount:document.querySelectorAll(".js-plotly-plot").length, extraChartCount:document.querySelectorAll(".dashboard-main > section:not(.virus-cards-section) .unified-trend-chart").length, yTicks:first.querySelectorAll(".ytick").length, yAxisLabels:g._fullLayout.yaxis.showticklabels, traceData:g.data.map(t=>({name:t.name,x:Array.from(t.x||[]),y:Array.from(t.y||[]),dash:t.line?.dash,mode:t.mode})), cardSize:[Math.round(box.width),Math.round(box.height)], modelCards:document.querySelectorAll(".mpox-model-card").length, detailButtons:document.querySelectorAll(".mpox-expand-button").length, cardCount:cards.length,cardFont:getComputedStyle(cards[0]).fontFamily,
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
        for key in ["chartCount","extraChartCount","yTicks","yAxisLabels","traceData","cardSize","forecastRows","observedRows"]:
            assert x[key]==y[key],(key,x[key],y[key])
        assert y["yTicks"]>0 and y["yAxisLabels"] is True,y
        assert y["extraChartCount"]==0 and y["modelCards"]==0 and y["detailButtons"]==0,y
        assert y["forecastRows"]>0 and y["observedRows"]>0,y
        assert "legacy preview, not validated" in y["footer"],y
        assert not y["overflow"],y
    browser.close()
print("PASS: native card parity, regional ordering, typography, responsive layout, actual chart traces, y-axis labels, forecast parity, no extra chart.")
