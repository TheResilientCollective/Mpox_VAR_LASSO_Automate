from playwright.sync_api import sync_playwright
import json
URL="https://deploy-preview-57--resilienthub-forecasts.netlify.app/?details=1"
FEED="https://raw.githubusercontent.com/TheResilientCollective/Mpox_VAR_LASSO_Automate/staging/mpox-output/staging-output/status.json"
with sync_playwright() as p:
    browser=p.chromium.launch(headless=True)
    for width,height in [(1440,1000),(390,844)]:
        page=browser.new_page(viewport={"width":width,"height":height})
        errors=[]
        page.on("pageerror",lambda e:errors.append(str(e)))
        page.goto(URL,wait_until="domcontentloaded",timeout=60000)
        expand=page.get_by_role("button",name="Open San Diego details",exact=True)
        expand.wait_for(timeout=60000)
        assert page.locator(".virus-card.card:not(.mpox-model-card) .card-title").all_text_contents()==["San Diego","Los Angeles County","Washington","Texas","Illinois","Florida","Georgia","New York City"]
        expand.click()
        dialog=page.get_by_role("dialog")
        dialog.wait_for()
        assert dialog.get_by_role("heading",name="San Diego",exact=True).is_visible()
        assert "Weekly incidence" in dialog.inner_text()
        dialog.get_by_role("button",name="View weekly data").click()
        assert dialog.get_by_role("columnheader",name="Reported cases").is_visible()
        page.screenshot(path=f"mpox-details-{width}.png",full_page=True)
        page.keyboard.press("Escape")
        assert not dialog.is_visible()
        assert expand.evaluate("(e)=>e===document.activeElement")
        page.get_by_role("button",name="Open Illinois details").click()
        assert dialog.get_by_role("heading",name="Illinois",exact=True).is_visible()
        assert "Forecast availability" in dialog.inner_text()
        dialog.get_by_role("button",name="Close details").click()
        model=page.locator(".mpox-model-card")
        model.get_by_text("Prior-month issued forecasts not yet verified.",exact=False).wait_for()
        model.get_by_text("3/4 weeks scored",exact=False).wait_for(timeout=30000)
        assert model.get_by_role("row").filter(has_text="ARIMA").inner_text().strip().endswith("3.5")
        assert model.locator("tbody tr").count()>=5
        model.get_by_role("button",name="View model details").click()
        assert dialog.get_by_role("heading",name="Model performance",exact=True).is_visible()
        assert "Historical issued forecasts are not yet verified" in dialog.inner_text()
        dialog.get_by_role("heading",name="Prior four completed weeks · retrospective").wait_for(timeout=30000)
        assert "3/4 observed weeks" in dialog.inner_text()
        assert dialog.get_by_text("Reference withheld",exact=True).is_visible()
        page.screenshot(path=f"mpox-models-{width}.png",full_page=True)
        dialog.get_by_role("button",name="Close details").click()
        assert not errors,errors
        assert page.evaluate("document.documentElement.scrollWidth<=innerWidth+2")
        print(json.dumps({"width":width,"regional_cards":8,"model_card":True,"dialog":True,"keyboard_close":True,"focus_return":True,"missing_history_explicit":True}))
        page.close()
    browser.close()
print("PASS: native progressive disclosure and model comparison.")
