"""docs/REPORT.md → docs/REPORT.html → (Windows Chrome headless) docs/REPORT.pdf
사용법: python scripts/md2pdf.py docs/REPORT.md   (markdown 패키지 필요, WSL에서 Windows Chrome 사용)"""
import pathlib, shutil, subprocess, sys
import markdown

src = pathlib.Path(sys.argv[1]).resolve()
html_body = markdown.markdown(src.read_text(encoding="utf-8"), extensions=["tables", "fenced_code", "sane_lists"])
css = """
@page { size: A4; margin: 16mm 14mm; }
body { font-family: 'Malgun Gothic', 'Apple SD Gothic Neo', sans-serif; font-size: 10pt; line-height: 1.55; color: #1a1a1a; }
h1 { font-size: 18pt; border-bottom: 2px solid #1f3a5f; padding-bottom: 4px; color: #1f3a5f; }
h2 { font-size: 14pt; color: #1f3a5f; border-bottom: 1px solid #c9d3e0; padding-bottom: 2px; margin-top: 22px; page-break-after: avoid; }
h3 { font-size: 11.5pt; color: #2b4c7e; page-break-after: avoid; }
table { border-collapse: collapse; width: 100%; margin: 8px 0; font-size: 8.8pt; page-break-inside: auto; }
tr { page-break-inside: avoid; }
th, td { border: 1px solid #c9d3e0; padding: 3px 5px; vertical-align: top; }
th { background: #eef2f7; }
code { font-family: Consolas, 'D2Coding', monospace; font-size: 8.6pt; background: #f3f5f8; padding: 0 2px; }
pre { background: #f6f8fa; border: 1px solid #dde3ea; padding: 6px 8px; font-size: 7.6pt; line-height: 1.3; white-space: pre; overflow: hidden; page-break-inside: avoid; }
pre code { background: none; padding: 0; font-size: 7.6pt; }
blockquote { color: #555; border-left: 3px solid #c9d3e0; margin: 6px 0; padding-left: 8px; }
"""
html = f"<!doctype html><html lang='ko'><head><meta charset='utf-8'><title>{src.stem}</title><style>{css}</style></head><body>{html_body}</body></html>"
win_tmp = pathlib.Path("/mnt/c/Users/kyung/AppData/Local/Temp/kkreport"); win_tmp.mkdir(parents=True, exist_ok=True)
import re
def _img(m):  # 로컬 이미지는 Windows 임시 폴더로 복사하고 경로를 바꾼다 (Chrome이 WSL 경로를 못 읽음)
    path = (src.parent / m.group(1)).resolve()
    if not path.exists():
        return m.group(0)
    dst = win_tmp / f"img_{abs(hash(str(path)))}{path.suffix}"
    shutil.copy(path, dst)
    return f'src="{dst.name}"'
html = re.sub(r'src="([^":]+)"', _img, html)
html = html.replace("<img ", '<img style="max-width:100%;page-break-inside:avoid" ')
out_html = src.with_suffix(".html"); out_html.write_text(html, encoding="utf-8")
shutil.copy(out_html, win_tmp / "REPORT.html")
chrome = "/mnt/c/Program Files/Google/Chrome/Application/chrome.exe"
w = lambda p: subprocess.check_output(["wslpath", "-w", str(p)], text=True).strip()
subprocess.run([chrome, "--headless=new", "--disable-gpu", "--no-pdf-header-footer", f"--print-to-pdf={w(win_tmp / 'REPORT.pdf')}", "file:///" + w(win_tmp / "REPORT.html").replace("\\", "/")], check=True, capture_output=True, timeout=120)
shutil.copy(win_tmp / "REPORT.pdf", src.with_suffix(".pdf"))
print("written", src.with_suffix(".pdf"))
