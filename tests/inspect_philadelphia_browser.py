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
    # Inspect only marks and labels rendered on the public chart, not underlying records.
    public_marks=page.evaluate("""() => {
      const nodes=Array.from(document.querySelectorAll('svg rect,svg circle,svg path,[role=graphics-symbol],[role=img],[data-date],[data-week],[aria-label],[title]'));
      return nodes.map(n=>({tag:n.tagName,role:n.getAttribute('role'),label:n.getAttribute('aria-label'),title:n.getAttribute('title')||n.querySelector('title')?.textContent,date:n.getAttribute('data-date')||n.getAttribute('data-week'),cases:n.getAttribute('data-cases'),class:n.getAttribute('class')})).filter(x=>x.label||x.title||x.date||x.cases).slice(0,350)
    }""")
    print(json.dumps({"public_chart_marks":public_marks}))
    print(json.dumps({"public_chart_structure":page.evaluate("""() => ({svg:document.querySelectorAll('svg').length,rect:document.querySelectorAll('svg rect').length,canvas:document.querySelectorAll('canvas').length,table:document.querySelectorAll('table').length,inputs:Array.from(document.querySelectorAll('input')).map(n=>({type:n.type,value:n.value,aria:n.getAttribute('aria-label'),min:n.min,max:n.max}))})""")}))
    # Tableau's public accessibility navigation exposes the same plotted marks
    # to keyboard users. Do not request underlying case-level data.
    try:
        chart=page.locator('[aria-label*="Bar chart of Week of Event Date count"]').first
        chart.focus()
        page.keyboard.press("Enter")
        page.wait_for_timeout(250)
        # First Enter focuses the marks region; second enters the public marks.
        page.keyboard.press("Enter")
        page.wait_for_timeout(250)
        def focused_mark():
            return page.evaluate("""() => {let a=document.activeElement;return {tag:a?.tagName,aria:a?.getAttribute('aria-label'),text:a?.innerText?.slice(0,500),role:a?.getAttribute('role'),active:a?.getAttribute('aria-activedescendant'),live:Array.from(document.querySelectorAll('[aria-live]')).map(n=>n.innerText).filter(Boolean).slice(0,8)}}""")
        marks=[focused_mark()]
        for _ in range(260):
            page.keyboard.press("ArrowRight")
            page.wait_for_timeout(25)
            m=focused_mark()
            if m!=marks[-1]:marks.append(m)
        print(json.dumps({"public_keyboard_marks":marks[:270]}))
        page.keyboard.press("Escape")
    except Exception as e: print(json.dumps({"keyboard_access_error":str(e)[:300]}))
    # Public visual marks only. Hover the plotted weekly series and collect
    # tooltips as a viewer could; do not inspect restricted underlying data.
    try:
        chart=page.locator('[aria-label*="Bar chart of Week of Event Date count"]').first
        chart.scroll_into_view_if_needed()
        box=chart.bounding_box()
        print(json.dumps({"weekly_chart_bounds":box,"chart_public_label":chart.get_attribute("aria-label")}))
        if box and box["width"]>100 and box["height"]>50:
            # Search across the bar baseline and intermediate heights. Record
            # only the publicly rendered tooltip, never interpret absence as 0.
            tooltips=set()
            for yfrac in (.87,.78,.65,.50):
                for xfrac in range(8,993,3):
                    page.mouse.move(box["x"]+box["width"]*xfrac/1000,box["y"]+box["height"]*yfrac)
                    page.wait_for_timeout(60)
                    tip=page.evaluate("""() => [...document.querySelectorAll('[role=tooltip],.tab-tooltip,.tabTooltip,.tab-tooltip-content,.tab-viz-tooltip')].filter(e=>e.getBoundingClientRect().width>0 && getComputedStyle(e).visibility!=='hidden').map(e=>e.innerText).filter(Boolean).join(' | ')""")
                    if tip and tip not in tooltips:
                        tooltips.add(tip)
                        print(json.dumps({"public_weekly_tooltip":tip[:1200]}),flush=True)
            print(json.dumps({"public_weekly_tooltips_count":len(tooltips)}))
    except Exception as e: print(json.dumps({"public_hover_error":str(e)[:250]}))
    page.screenshot(path="philadelphia-public-dashboard.png",full_page=True)
    browser.close()
