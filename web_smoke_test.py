"""Virtual-environment smoke test for the Lisen web build.

Serves build/web on localhost, opens it in headless Chromium, and drives
the simulator buttons by clicking their on-screen positions (Flutter web
renders to canvas, so there is no DOM text to select). Screenshots after
each gesture go to screenshots/ for visual verification.

Usage: python3 web_smoke_test.py
Requires: pip install playwright (browsers in ~/.cache/ms-playwright)
"""
import http.server
import functools
import os
import socketserver
import threading
import sys

from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__))
WEB_DIR = os.path.join(HERE, "build", "web")
SHOTS = os.path.join(HERE, "screenshots")
PORT = 8945
EXE = os.path.expanduser(
    "~/.cache/ms-playwright/chromium-1248/chrome-linux64/chrome"
)

# Button centres in the 390x844 viewport, measured from the actual PNG
# pixel positions (hover-probe + colour scan): Tap pill spans y 352-388.
TAP = (70, 370)
SCROLL_DOWN = (200, 413)
CLAP = (300, 413)


def serve():
    handler = functools.partial(
        http.server.SimpleHTTPRequestHandler, directory=WEB_DIR
    )
    socketserver.TCPServer.allow_reuse_address = True
    httpd = socketserver.TCPServer(("127.0.0.1", PORT), handler)
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    return httpd


def main():
    os.makedirs(SHOTS, exist_ok=True)
    httpd = serve()
    try:
        with sync_playwright() as p:
            browser = p.chromium.launch(executable_path=EXE, args=["--no-sandbox"])
            page = browser.new_page(viewport={"width": 390, "height": 844})
            errors = []
            page.on("pageerror", lambda e: errors.append(str(e)))
            page.goto(f"http://127.0.0.1:{PORT}/", wait_until="load")
            page.wait_for_timeout(10000)
            page.screenshot(path=os.path.join(SHOTS, "01-loaded.png"))

            page.mouse.click(*TAP)
            page.wait_for_timeout(1200)
            page.screenshot(path=os.path.join(SHOTS, "02-after-tap.png"))

            page.mouse.click(*SCROLL_DOWN)
            page.wait_for_timeout(1500)
            page.screenshot(path=os.path.join(SHOTS, "03-after-scroll.png"))

            page.mouse.click(*CLAP)
            page.wait_for_timeout(1200)
            page.screenshot(path=os.path.join(SHOTS, "04-after-clap.png"))

            # Now scroll the page down once to read the list + event log,
            # which shows every gesture above in order.
            page.mouse.wheel(0, 1000)
            page.wait_for_timeout(800)
            page.screenshot(path=os.path.join(SHOTS, "05-event-log.png"))

            print("SMOKE RAN: tap, scroll down, clap clicked in headless Chromium")
            print(f"screenshots in {SHOTS} — verify reactions visually")
            if errors:
                print("page errors:", errors[:5])
            browser.close()
    finally:
        httpd.shutdown()


if __name__ == "__main__":
    sys.exit(main())
