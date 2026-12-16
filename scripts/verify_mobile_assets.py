"""Fail packaging when an HTML/CSS reference is missing in the app bundle."""
import re
import sys
from pathlib import Path
from urllib.parse import unquote, urlsplit

root = Path(sys.argv[1])
assert (root / "index.html").is_file(), f"No index.html under {root}"
html = (root / "index.html").read_text()
references = re.findall(r'(?:src|href)=["\']([^"\']+)["\']', html)
references += re.findall(r'url\(["\']?([^"\')]+)', ''.join(p.read_text() for p in root.rglob('*.css')))
assert any('.js' in r for r in references) and any('.css' in r for r in references)
for reference in references:
    parsed = urlsplit(reference)
    if parsed.scheme or reference.startswith('//') or reference.startswith('data:'):
        continue
    path = root / unquote(parsed.path).lstrip('/')
    assert path.is_file() and path.stat().st_size, f"Missing or empty: {reference} => {path}"
for name in ('assets/seal.jpeg', 'assets/design-reference.webp', 'icon.svg'):
    assert (root / name).is_file(), f"Missing: {name}"
print(f"Checked {len(references)} references and images under {root}")
