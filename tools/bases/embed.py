"""Pastes player/bases/*.json into player/index.html between the BASES markers, so the player stays one file."""
import json, os, re, glob
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
bases = {os.path.splitext(os.path.basename(p))[0]: json.load(open(p)) for p in sorted(glob.glob(os.path.join(ROOT, 'player/bases/*.json')))}
html_path = os.path.join(ROOT, 'player/index.html')
html = open(html_path).read()
block = '/*BASES*/const BASES = ' + json.dumps(bases, separators=(',', ':')) + ';/*END BASES*/'
html, n = re.subn(r'/\*BASES\*/.*?/\*END BASES\*/', lambda m: block, html, flags=re.S)
assert n == 1, 'markers not found'
open(html_path, 'w').write(html)
print('embedded', list(bases), os.path.getsize(html_path), 'bytes')
