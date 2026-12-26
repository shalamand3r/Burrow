# Lint 🐰
### Forgotten app icons change over time!

---

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="LintIconDark.png">
    <img src="LintIconLight.png" width="280" alt="Lint icon" style="border-radius: 18px;">
  </picture>
</p>

---

## Compatibility

Supports **rootless jailbreaks** on iOS 15.0 and later (`arm64` / `arm64e`). Tested on **iOS 17.0 with Dopamine** and the iOS 16.4 simulator.

Download from **[Releases](https://github.com/shalamand3r/Lint/releases)** or **[Add my Sileo Repo](https://shalamand3r.github.io)**

---

## What it does

- **Starts from real history:** reads the app usage history iOS already keeps, so unused apps update right after installing.
- **Four styles:** pick between dust, snow, cobwebs, and moss. Once an icon is completely covered, something moves in.
- **Cleans up easily:** touch and hold an icon and tap **Dust Off**, or just open the app.
- **Stays out of the way:** Dust Off only shows up when needed, with no extra gestures on your Home Screen.

Folders, widgets, and the App Library stay clean. Apps inside an open folder still change over time.

---

## Settings

Open **Settings → Lint**. Changes apply right away.

- **Style:** Dust, Snow, Cobwebs, or Moss
- **Fully Covered After:** 3 days, 1 week, 2 weeks (default), or 1 month. Icons stay clean for the first day.
- **Extra Details:** hair, icicles, dew, flowers, and whatever moves in at the end
- **Haptics:** soft tick while wiping an icon clean

---

## Build

Needs [Theos](https://theos.dev) and an iOS 16.5 SDK.

```sh
gmake package
```

---

## Credits

- A free alternative to Christian's [Dust](https://chariz.com/buy/dust).

---

<p align="center">
  <a href="https://github.com/shalamand3r/Lint/releases"><img src="https://img.shields.io/github/downloads/shalamand3r/Lint/total?style=plastic&logo=github&label=Downloads&color=fda7ac"></a>
  <a href="https://ko-fi.com/shalamand3r"><img src="https://img.shields.io/badge/Support%20me-ff5e5b?style=plastic&logo=kofi&labelColor=555" alt="Support me on Ko-fi"></a>
</p>
