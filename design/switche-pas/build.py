"""Puts the drawn switch and the listings into the pages. Run from the repo root:
   python3 design/switche-pas/build.py
Edit design/switche-pas/index.src.html, never site/index.html."""
import pathlib, subprocess, sys, tempfile
here = pathlib.Path(__file__).parent; site = here.parent.parent/'site'
with tempfile.TemporaryDirectory() as t:
    subprocess.run([sys.executable, here/'draw.py', t], check=True)
    body = (pathlib.Path(t)/'switch-body.svgfrag').read_text()
svg = f'<svg viewBox="0 88 460 360" aria-hidden="true" focusable="false">{body}</svg>'
for src in here.glob('*.src.html'):
    out = src.read_text().replace('<!--INTERRUPTEUR-->', svg)
    assert '<!--INTERRUPTEUR' not in out
    (site/src.name.replace('.src', '')).write_text(out); print(src.name, len(out))
