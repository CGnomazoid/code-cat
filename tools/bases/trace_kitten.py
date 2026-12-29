"""Traces Aster's idle frame from Resources/spritesheet.png into a recolorable vector base for the web player.

Each pixel is sorted into a role (a shade of fur, a stripe, an outline, a white patch, pink, iris), the
roles get unique stand-in colors, and vtracer turns that into stacked shapes. The player then fills each
role from the pet's DNA colors, so the art keeps all its shading in any coat.

Run:  python3 tools/bases/trace_kitten.py   (needs pillow, numpy, vtracer)
Writes player/bases/kitten.json; tools/bases/embed.py pastes it into player/index.html.
"""
import json, re, os, numpy as np, vtracer
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
UP = 3                      # trace at 3x for smoother curves
NECK = 112                  # frame y where the head group ends
SPECKLE = 8
GROW = 3                    # px at trace scale
EYES = [(96.2, 95, 6.8, 5.4), (123.1, 90.6, 6.3, 7.5)]   # iris boxes: olive pixels elsewhere are edge blends, not eyes

# Source colors in Aster's art, and the role each one plays.
ANCHORS = [
    ('dd', '#180e09'), ('d', '#37261f'), ('s3', '#443732'), ('s2', '#58473e'), ('s1', '#69564f'),
    ('b0', '#81695b'), ('b', '#937767'), ('b1', '#a28672'), ('b2', '#b49988'),
    ('p', '#d4a49a'), ('w0', '#e2c5bc'), ('w', '#f6efeb'),
    ('e0', '#766d42'), ('e', '#a59b61'), ('e1', '#bcb16f'),
]
DARK = {'dd', 'd', 's3', 's2'}

def hexrgb(h): return np.array([int(h[i:i + 2], 16) for i in (1, 3, 5)], float)

def main():
    sheet = Image.open(os.path.join(ROOT, 'Resources/spritesheet.png')).convert('RGBA')
    frame = sheet.crop((0, 0, 192, 208))
    big = np.array(frame.resize((192 * UP, 208 * UP), Image.LANCZOS)).astype(float)
    H, W = big.shape[:2]
    rgb, alpha = big[:, :, :3], big[:, :, 3]
    opaque = alpha > 128
    # un-premultiply-ish: edge pixels blend with transparent black, so judge them by their own color
    names = [n for n, _ in ANCHORS]
    cols = np.stack([hexrgb(h) for _, h in ANCHORS])
    d = ((rgb[:, :, None, :] - cols[None, None]) ** 2).sum(-1)
    lab = d.argmin(-1)
    ys0, xs0 = np.mgrid[0:H, 0:W] / UP
    in_eye = np.zeros((H, W), bool)
    for ex, ey, rx, ry in EYES: in_eye |= ((xs0 - ex) / rx) ** 2 + ((ys0 - ey) / ry) ** 2 < 1
    iris_ids = [i for i, (n, _) in enumerate(ANCHORS) if n.startswith('e')]
    d2 = d.copy(); d2[:, :, iris_ids] = 1e12
    lab = np.where(np.isin(lab, iris_ids) & ~in_eye, d2.argmin(-1), lab)
    ys, xs = np.mgrid[0:H, 0:W] / UP

    # distance from the outside, in frame pixels: darks deep inside the fur are stripes, darks at the edge are outline
    inside = opaque.copy(); dist = np.zeros((H, W))
    m = opaque.copy()
    for step in range(1, 40):
        m = m & np.roll(m, 1, 0) & np.roll(m, -1, 0) & np.roll(m, 1, 1) & np.roll(m, -1, 1)
        dist[m] = step / UP
    rim = opaque & (dist < 2.6) & (rgb.mean(-1) > 150)    # the light sticker edge around the art: dropped
    opaque = opaque & ~rim
    face = (xs > 84) & (xs < 136) & (ys > 78) & (ys < 116)        # eye rims, nose, mouth stay as lines
    pink_nose = (xs > 104) & (xs < 120) & (ys > 100) & (ys < 112)

    role = np.full((H, W), '', dtype=object)
    for i, n in enumerate(names):
        sel = opaque & (lab == i)
        if n in DARK:
            stripe = sel & (dist > 3.2) & ~face
            role[stripe] = 'st_' + n
            role[sel & ~stripe] = 'ln_' + n
        elif n in ('w', 'w0'):
            part = np.where(ys < 118, 'm', np.where(ys < 176, 'c', 's'))
            role[sel] = np.char.add(n + '_', part.astype(str)).astype(object)[sel]
        elif n == 'p':
            role[sel & pink_nose] = 'n'
            role[sel & ~pink_nose] = 'p'
        else:
            role[sel] = n
    hl = opaque & in_eye & (rgb.mean(-1) > 120) & ~np.isin(lab, iris_ids)   # catchlights in the eyes
    role[hl] = 'hl'

    ORDER = ['s1', 'b0', 'b', 'b1', 'b2', 'w0_s', 'w0_c', 'w0_m', 'w_s', 'w_c', 'w_m', 'p', 'n', 'e0', 'e', 'e1', 'hl',
             'st_s2', 'st_s3', 'st_d', 'st_dd', 'ln_s2', 'ln_s3', 'ln_d', 'ln_dd']
    rank = np.full((H, W), -1)
    for k, r in enumerate(ORDER): rank[role == r] = k
    rank[opaque & (rank < 0)] = 0

    def path_of(mask):
        img = np.full((H, W, 4), 255, np.uint8); img[mask, :3] = 0
        cfg = vtracer.Config(clustering='binary', mode='spline', filter_speckle=SPECKLE, corner_threshold=70,
                             length_threshold=6.0, splice_threshold=45, path_precision=1)
        svg = cfg.convert_pixels(img.tobytes(), W, H)
        out = ''
        for m_ in re.finditer(r'<path d="([^"]+)" fill="(#[0-9A-Fa-f]{6})"(?: transform="translate\(([-\d.]+),([-\d.]+)\)")?', svg):
            dpath = m_.group(1)
            tx, ty = float(m_.group(3) or 0), float(m_.group(4) or 0)
            cmd, k, dd_ = '', 0, ''
            for tok in re.findall(r'[A-Za-z]|-?\d*\.?\d+', dpath):
                if tok.isalpha(): cmd, k = tok, 0; dd_ += tok; continue
                v = float(tok)
                if cmd == 'M': v += tx if k % 2 == 0 else ty
                k += 1
                t = ('%.1f' % (v / UP)).rstrip('0').rstrip('.')
                if t in ('-0', ''): t = '0'
                dd_ += ('' if (dd_[-1].isalpha() or t.startswith('-')) else ',') + t
            out += dd_
        return out

    def grow(m, r):
        out = m.copy()
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                if dx * dx + dy * dy <= r * r: out |= np.roll(np.roll(m, dy, 0), dx, 1)
        return out

    def trace(region, under):
        # each role on its own, grown a little so neighbours overlap with no gaps; the silhouette goes underneath
        layers = [['ln_d', path_of(under)]]
        for k, r in enumerate(ORDER):
            sel = region & (rank == k)
            if sel.sum() < SPECKLE: continue
            d_ = path_of((sel | (grow(sel, GROW) & (rank > k))) & region)   # grow only under shapes drawn later
            if d_: layers.append([r, d_])
        return layers

    head = trace(opaque & (ys < NECK), opaque & (ys < NECK - 4))
    body = trace(opaque & (ys > 98), opaque & (ys > 98))

    # eyes, for the blink lids: fit each iris blob
    eyes = []
    iris = opaque & np.isin(lab, [names.index('e0'), names.index('e'), names.index('e1')]) & face
    for side in (xs < 108, xs >= 108):
        sel = iris & side
        if sel.sum():
            ey, ex = ys[sel], xs[sel]
            eyes.append([round(float(ex.mean()), 1), round(float(ey.mean()), 1), round(float(ex.max() - ex.min()) / 2 + 1.5, 1), round(float(ey.max() - ey.min()) / 2 + 1.5, 1)])

    o = np.where(np.array(frame)[:, :, 3] > 20)
    eyes = [list(e) for e in EYES]
    data = {'box': [int(o[1].min()), int(o[0].min()), int(o[1].max()), int(o[0].max())], 'neck': NECK, 'eyes': eyes,
            'head': head, 'body': body}
    os.makedirs(os.path.join(ROOT, 'player/bases'), exist_ok=True)
    path = os.path.join(ROOT, 'player/bases/kitten.json')
    json.dump(data, open(path, 'w'), separators=(',', ':'))
    print('roles', sorted(set(role[opaque])))
    print('wrote', path, os.path.getsize(path), 'bytes; head', len(head), 'body', len(body), 'eyes', eyes)

if __name__ == '__main__':
    main()
