# Example testing session (walk-through)

This walk-through uses a **local lab** you control. Never use it against sites you are not authorized to test.

## 0. Lab target

On a laptop in your LAN, run any small web app you own, e.g.:

```bash
mkdir lab && cd lab && echo '<!doctype html><h1>Lab</h1><script>fetch("/api.json").then(r=>r.json()).then(console.log)</script>' > index.html
echo '{"user":"demo","role":"viewer"}' > api.json
python3 -m http.server 8080
```

Assume the laptop is `192.168.1.20`.

## 1. Discover the lab machine

1. Open **اسکن شبکه** → *استاندارد* → **شروع اسکن شبکه**.
2. The laptop should appear with method `tcp-open:8080` or `tcp-refused:…`.
3. Open it in **دستگاه‌ها** → **ارزیابی** → custom ports `8080` → confirm authorization. Port 8080 should be *باز (Open)*, service `HTTP-proxy/alt`.

## 2. Create a session with an explicit scope

**وب تستر → جلسات → شروع جلسه آزمون جدید**

```
Name:    Lab audit
Domains: http://192.168.1.20:8080
[x] I own / am authorized to test these domains
```

The session bar turns green and shows the scope.

## 3. Browse

**مرورگر** → `http://192.168.1.20:8080/`. The indicator shows *در محدوده* and *fetch/XHR ابزارگذاری شد*. Plain-HTTP is shown with an open-lock icon.

**تاریخچه HTTP** now lists:

| Source | Method | Path | Status |
|---|---|---|---|
| ناوبری | GET | `/` | — (navigation responses are not exposed by WebView) |
| fetch | GET | `/api.json` | 200 |

Open the fetch entry → **پاسخ** → *JSON* tab shows a collapsible tree.

## 4. Intercept and edit

1. **اینترسپتور** → enable.
2. Reload the page. The `fetch("/api.json")` call pauses with a countdown.
3. **ویرایش** → change the URL to `/api.json?debug=1` → **ارسال**. The page receives the response of the edited request; history marks it *edited*.
4. Leave a request alone for 30 s: it is forwarded automatically (*مهلت → ارسال*).
5. Disable the interceptor; browsing continues normally.

## 5. Replay and compare

1. History → `/api.json` → **ارسال به ریپیتر**.
2. Change the method to `POST`, add header `Content-Type: application/json`, body `{"role":"admin"}`.
3. **ارسال (با تأیید)** → the dialog shows destination `192.168.1.20`, warns about HTTP and the state-changing method, and requires an extra acknowledgement.
4. `python -m http.server` answers `501 Unsupported method` — a separate history record linked to the original.
5. Send the original GET again, tick both responses under *ارسال‌های این تب* → **مقایسه**: status 200 vs 501, header and body diffs are highlighted.

## 6. Passive analysis

Request detail → **یافته‌ها → اجرای تحلیل غیرفعال**. Expected observations for this lab:

* *ارسال درخواست از طریق HTTP رمزنشده* — Low (Medium for the POST with a body)
* *هدر Content-Security-Policy وجود ندارد* — Informational (HTML page)
* *محافظت در برابر قاب‌گذاری دیده نشد* — Informational
* *هدر X-Content-Type-Options: nosniff وجود ندارد* — Informational

Each explains why it was generated and how to verify manually; none is presented as a confirmed vulnerability.

## 7. Report and clean up

1. **جلسات → Lab audit → پایان** (history is preserved, in-memory originals are wiped).
2. **گزارش** → PDF → keep *حذف اطلاعات حساس* on → share/save.
3. When finished: **حذف** the session, or **تنظیمات → حذف همه داده‌های وب تستر**.
