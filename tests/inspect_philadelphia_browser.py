"""Only inspect the publicly visible guest dashboard. Do not authenticate."""
from playwright.sync_api import sync_playwright
import json
url="https://healthviz.phila.gov/t/PublicHealth/views/MonkeypoxPublicDashboard/Story?:embed=yes&:showVizHome=no&:toolbar=yes"
with sync_playwright() as p:
    browser=p.chromium.launch(headless=True)
    page=browser.new_page(viewport={"width":1440,"height":1000})
    r=page.goto(url,wait_until="domcontentloaded",timeout=60000)
    page.wait_for_timeout(4000)
    print(json.dumps({"status":r.status if r else None,"title":page.title(),
        "body":page.locator("body").inner_text()[:3000],
        "frames":[f.url.split("?")[0] for f in page.frames]}))
    for frame in page.frames:
        try:
            print(json.dumps({"frame":frame.url.split("?")[0],
                "visible_buttons":frame.get_by_role("button").all_text_contents()[:40],
                "visible_tabs":frame.get_by_role("tab").all_text_contents()[:40],
                "visible_text":frame.locator("body").inner_text(timeout=5000)[:3000]}))
        except Exception as e: print(str(e)[:200])
    page.screenshot(path="philadelphia-public-dashboard.png",full_page=True)
    browser.close()
