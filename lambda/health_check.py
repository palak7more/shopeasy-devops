"""ShopEasy health check (Lab 12).

Opens the app's /health page and reports whether the site is UP or DOWN.
Set the environment variable APP_URL (for example http://<k3s-public-ip>),
or pass {"url": "http://..."} in the test event.
"""

import json
import os
import urllib.request
from datetime import datetime, timezone


def lambda_handler(event, context):
    url = event.get("url") or os.environ.get("APP_URL")
    checked_at = datetime.now(timezone.utc).isoformat()

    if not url:
        return {"status": "ERROR", "error": "Set APP_URL or pass a url", "checked_at": checked_at}

    try:
        with urllib.request.urlopen(url.rstrip("/") + "/health", timeout=5) as response:
            body = json.loads(response.read().decode())
            return {
                "site": url,
                "status": body.get("status", "UNKNOWN"),
                "version": body.get("version"),
                "http_code": response.status,
                "checked_at": checked_at,
            }
    except Exception as error:
        return {"site": url, "status": "DOWN", "error": str(error), "checked_at": checked_at}
