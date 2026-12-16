#!/usr/bin/env python3
"""Generate ChromeOS Material You rounded SVG icon pack (ChromeOS-Icons)."""

from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent / "icons" / "ChromeOS-Icons"

INDEX_THEME = """[Icon Theme]
Name=ChromeOS-Icons
Comment=ChromeOS Material You Rounded Icons for KDE Plasma 6
Inherits=breeze,hicolor
Directories=scalable/places,scalable/apps,scalable/mimetypes

[scalable/places]
Size=48
MinSize=16
MaxSize=256
Type=Scalable
Context=Places

[scalable/apps]
Size=48
MinSize=16
MaxSize=256
Type=Scalable
Context=Applications

[scalable/mimetypes]
Size=48
MinSize=16
MaxSize=256
Type=Scalable
Context=MimeTypes
"""

def svg_wrap(body: str) -> str:
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48">\n'
        + body
        + "\n</svg>\n"
    )

PLACES = {
    "folder": svg_wrap("""
  <path d="M6 12c0-2.2 1.8-4 4-4h10l4 4h14c2.2 0 4 1.8 4 4v20c0 2.2-1.8 4-4 4H10c-2.2 0-4-1.8-4-4V12z" fill="#669DF6"/>
  <rect x="6" y="16" width="36" height="24" rx="4" fill="#8AB4F8"/>
"""),
    "user-home": svg_wrap("""
  <path d="M6 12c0-2.2 1.8-4 4-4h10l4 4h14c2.2 0 4 1.8 4 4v20c0 2.2-1.8 4-4 4H10c-2.2 0-4-1.8-4-4V12z" fill="#4285F4"/>
  <rect x="6" y="16" width="36" height="24" rx="4" fill="#8AB4F8"/>
  <path d="M24 21l-8 6.5V35h5v-5h6v5h5v-7.5L24 21z" fill="#041E49" opacity="0.85"/>
"""),
    "folder-download": svg_wrap("""
  <path d="M6 12c0-2.2 1.8-4 4-4h10l4 4h14c2.2 0 4 1.8 4 4v20c0 2.2-1.8 4-4 4H10c-2.2 0-4-1.8-4-4V12z" fill="#4285F4"/>
  <rect x="6" y="16" width="36" height="24" rx="4" fill="#8AB4F8"/>
  <path d="M24 21v10m-4.5-4.5L24 31l4.5-4.5M18 34h12" stroke="#041E49" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" fill="none"/>
"""),
    "folder-documents": svg_wrap("""
  <path d="M6 12c0-2.2 1.8-4 4-4h10l4 4h14c2.2 0 4 1.8 4 4v20c0 2.2-1.8 4-4 4H10c-2.2 0-4-1.8-4-4V12z" fill="#4285F4"/>
  <rect x="6" y="16" width="36" height="24" rx="4" fill="#8AB4F8"/>
  <rect x="18" y="21" width="12" height="14" rx="2" fill="#041E49" opacity="0.8"/>
  <path d="M20.5 25h7M20.5 28.5h7M20.5 32h4.5" stroke="#FFFFFF" stroke-width="1.6" stroke-linecap="round"/>
"""),
    "user-desktop": svg_wrap("""
  <rect x="5" y="9" width="38" height="30" rx="6" fill="#4285F4"/>
  <rect x="8" y="12" width="32" height="20" rx="3" fill="#D2E3FC"/>
  <rect x="15" y="34" width="18" height="3" rx="1.5" fill="#FFFFFF" opacity="0.9"/>
"""),
}

APPS = {
    "system-file-manager": svg_wrap("""
  <circle cx="24" cy="24" r="21" fill="#4285F4"/>
  <path d="M13 17c0-1.7 1.3-3 3-3h6l2.5 2.5H32c1.7 0 3 1.3 3 3v11.5c0 1.7-1.3 3-3 3H16c-1.7 0-3-1.3-3-3V17z" fill="#FFFFFF"/>
  <rect x="13" y="20" width="22" height="14" rx="3" fill="#D2E3FC"/>
"""),
    "utilities-terminal": svg_wrap("""
  <circle cx="24" cy="24" r="21" fill="#202124"/>
  <path d="M15 18l7 6-7 6" stroke="#8AB4F8" stroke-width="3" stroke-linecap="round" stroke-linejoin="round" fill="none"/>
  <path d="M24 30h9" stroke="#E8EAED" stroke-width="3" stroke-linecap="round"/>
"""),
    "system-settings": svg_wrap("""
  <circle cx="24" cy="24" r="21" fill="#5F6368"/>
  <circle cx="24" cy="24" r="10" fill="none" stroke="#FFFFFF" stroke-width="3.2" stroke-dasharray="4.2 3.1"/>
  <circle cx="24" cy="24" r="4.5" fill="#A8C7FA"/>
"""),
    "preferences-system": svg_wrap("""
  <circle cx="24" cy="24" r="21" fill="#5F6368"/>
  <circle cx="24" cy="24" r="10" fill="none" stroke="#FFFFFF" stroke-width="3.2" stroke-dasharray="4.2 3.1"/>
  <circle cx="24" cy="24" r="4.5" fill="#A8C7FA"/>
"""),
    "internet-web-browser": svg_wrap("""
  <circle cx="24" cy="24" r="21" fill="#1A73E8"/>
  <circle cx="24" cy="24" r="13" fill="none" stroke="#FFFFFF" stroke-width="2.2"/>
  <ellipse cx="24" cy="24" rx="6.5" ry="13" fill="none" stroke="#FFFFFF" stroke-width="2"/>
  <path d="M11 24h26" stroke="#FFFFFF" stroke-width="2"/>
"""),
}

MIMETYPES = {
    "text-x-generic": svg_wrap("""
  <rect x="10" y="6" width="28" height="36" rx="5" fill="#E8F0FE" stroke="#8AB4F8" stroke-width="1.5"/>
  <path d="M16 17h16M16 23h16M16 29h11" stroke="#1A73E8" stroke-width="2.4" stroke-linecap="round"/>
"""),
    "application-pdf": svg_wrap("""
  <rect x="10" y="6" width="28" height="36" rx="5" fill="#FCE8E6" stroke="#F28B82" stroke-width="1.5"/>
  <text x="24" y="28" text-anchor="middle" font-family="Noto Sans, sans-serif" font-size="11" font-weight="bold" fill="#C5221F">PDF</text>
"""),
    "image-x-generic": svg_wrap("""
  <rect x="8" y="8" width="32" height="32" rx="6" fill="#E6F4EA" stroke="#81C995" stroke-width="1.5"/>
  <circle cx="18" cy="18" r="3" fill="#1E8E3E"/>
  <path d="M12 34l8-9 6 6 4-4 6 7H12z" fill="#34A853"/>
"""),
    "audio-x-generic": svg_wrap("""
  <rect x="8" y="8" width="32" height="32" rx="6" fill="#F3E8FD" stroke="#C58AF9" stroke-width="1.5"/>
  <path d="M21 31V17l11-2v14" stroke="#8430CE" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round" fill="none"/>
  <circle cx="18" cy="31" r="3.5" fill="#8430CE"/>
  <circle cx="29" cy="29" r="3.5" fill="#8430CE"/>
"""),
    "video-x-generic": svg_wrap("""
  <rect x="8" y="8" width="32" height="32" rx="6" fill="#FEF7E0" stroke="#FDD663" stroke-width="1.5"/>
  <path d="M20 17l12 7-12 7V17z" fill="#EA8600"/>
"""),
}


def main():
    ROOT.mkdir(parents=True, exist_ok=True)
    (ROOT / "index.theme").write_text(INDEX_THEME, encoding="utf-8")

    for subdir, items in [
        ("scalable/places", PLACES),
        ("scalable/apps", APPS),
        ("scalable/mimetypes", MIMETYPES),
    ]:
        out_dir = ROOT / subdir
        out_dir.mkdir(parents=True, exist_ok=True)
        for name, content in items.items():
            (out_dir / f"{name}.svg").write_text(content.lstrip(), encoding="utf-8")

    print(f"Generated ChromeOS-Icons pack in {ROOT}")


if __name__ == "__main__":
    main()
