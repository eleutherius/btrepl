"""
Generate the animated replication diagram used by the README and the docs:
docs/assets/replication-light.svg and replication-dark.svg.

    python3 scripts/gen-replication-svg.py

The fonts of the docs site are embedded, because an SVG shown as an image
cannot load external files. Colors follow docs/assets/btrepl.css.
"""
import base64
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FONTS = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "docs/assets/fonts"
OUT = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "docs/assets"

def font(name):
    return base64.b64encode((FONTS / name).read_bytes()).decode()

PALETTES = {
    "light": dict(ground="#f2f2f3", surface="#e7e7ea", ink="#1d1f20", muted="#545457",
                  line="#416180", amber="#b7791f", green="#4f6b2f", red="#b3412f",
                  greenbg="#e3ead9", redbg="#f1dfdb"),
    "dark":  dict(ground="#16202b", surface="#1d2d3d", ink="#e3e7ec", muted="#a3adb8",
                  line="#94bce3", amber="#e0a84a", green="#9cc27a", red="#ef8a76",
                  greenbg="#22352a", redbg="#3a2526"),
}

T = 16  # seconds per loop
W, H = 880, 400
MX, MY, MW, MH = 40, 92, 250, 196            # master box
SX, SW, SH = 590, 250, 86                     # slave boxes
SY = [52, 157, 262]
ORIGIN = (MX + MW, MY + 128)                  # where packets leave the master

kf = []      # keyframe blocks
rules = []   # per-element animation rules

def appear(cls, at, until=97.0):
    kf.append(f"@keyframes {cls}{{0%,{at-0.4:.1f}%{{opacity:0}}{at:.1f}%,{until-1:.1f}%{{opacity:1}}{until:.1f}%,100%{{opacity:0}}}}")
    rules.append(f".{cls}{{animation:{cls} {T}s linear infinite}}")

def fade(cls, at, to=0.0, back=98.0):
    """Visible from the start, fades to `to` at `at`, restored at the loop end."""
    kf.append(f"@keyframes {cls}{{0%,{at-0.5:.1f}%{{opacity:1}}{at+1:.1f}%,{back-1:.1f}%{{opacity:{to}}}{back:.1f}%,100%{{opacity:1}}}}")
    rules.append(f".{cls}{{animation:{cls} {T}s linear infinite}}")

def travel(cls, start, end, dx, dy):
    kf.append(f"@keyframes {cls}{{0%,{start:.1f}%{{opacity:0;transform:translate(0px,0px)}}"
              f"{start+0.6:.1f}%{{opacity:1}}{end-0.6:.1f}%{{opacity:1}}"
              f"{end:.1f}%,100%{{opacity:0;transform:translate({dx}px,{dy}px)}}}}")
    rules.append(f".{cls}{{animation:{cls} {T}s linear infinite}}")

def chip(x, y, text, cls, tone="line", w=78):
    return (f'<g class="{cls}"><rect x="{x}" y="{y}" width="{w}" height="24" rx="4" class="chip-{tone}"/>'
            f'<text x="{x + w/2}" y="{y + 16.5}" class="mono chiptext-{tone}" text-anchor="middle">{text}</text></g>')

body = []
# ── clients ───────────────────────────────────────────────────────────────────
body.append('<g><rect x="345" y="8" width="190" height="34" rx="17" class="pill"/>'
            '<text x="440" y="30" class="label" text-anchor="middle">apps &amp; users</text></g>')
body.append(f'<path d="M 375 42 C 330 60, 230 62, {MX + MW/2} {MY}" class="serve serveA"/>')
fade("serveA", 52)
body.append(f'<path d="M 505 42 C 540 46, 580 40, {SX + 40} {SY[0]}" class="serve serveB"/>')
appear("serveB", 72)

# ── replication links ─────────────────────────────────────────────────────────
for i, y in enumerate(SY):
    body.append(f'<line x1="{ORIGIN[0]}" y1="{ORIGIN[1]}" x2="{SX}" y2="{y + SH/2}" class="link links"/>')
fade("links", 52, to=0.25)

# ── master ────────────────────────────────────────────────────────────────────
m = []
m.append(f'<rect x="{MX}" y="{MY}" width="{MW}" height="{MH}" rx="10" class="node"/>')
m.append(f'<text x="{MX + 18}" y="{MY + 30}" class="title">MASTER</text>')
m.append(f'<text x="{MX + 18}" y="{MY + 58}" class="mono small">@data</text>')
m.append(f'<rect x="{MX + 70}" y="{MY + 44}" width="{MW - 88}" height="20" rx="3" class="vol"/>')
m.append(f'<rect x="{MX + 72}" y="{MY + 46}" width="70" height="16" rx="2" class="blk"/>')
m.append(f'<rect class="blk2" x="{MX + 145}" y="{MY + 46}" width="26" height="16" rx="2" fill="currentColor"/>')
appear("blk2", 27)
m.append(f'<text x="{MX + 18}" y="{MY + 96}" class="small muted">read-only snapshots</text>')
m.append(chip(MX + 18, MY + 108, "snap 1", "msnap1"))
appear("msnap1", 4)
m.append(chip(MX + 104, MY + 108, "snap 2", "msnap2", tone="amber"))
appear("msnap2", 31)
m.append(f'<text x="{MX + 18}" y="{MY + 172}" class="small muted">btrepl serve · every interval</text>')
body.append('<g class="mbody">' + "".join(m) + "</g>")
fade("mbody", 52, to=0.3)

# failure overlay
body.append(f'<g class="fail"><rect x="{MX}" y="{MY}" width="{MW}" height="{MH}" rx="10" class="failbox"/>'
            f'<path d="M {MX + MW - 46} {MY + 16} l 26 26 m 0 -26 l -26 26" class="cross"/>'
            f'<rect x="{MX + 60}" y="{MY + MH/2 - 16}" width="{MW - 120}" height="32" rx="16" class="failpill"/>'
            f'<text x="{MX + MW/2}" y="{MY + MH/2 + 5.5}" class="label failtext" text-anchor="middle">master lost</text></g>')
appear("fail", 52)

# ── slaves ────────────────────────────────────────────────────────────────────
for i, y in enumerate(SY):
    s = [f'<rect x="{SX}" y="{y}" width="{SW}" height="{SH}" rx="10" class="node"/>',
         f'<text x="{SX + 18}" y="{y + 28}" class="title">SLAVE {i + 1}</text>',
         chip(SX + 18, y + 46, "snap 1", f"s{i}snap1"),
         chip(SX + 104, y + 46, "snap 2", f"s{i}snap2", tone="amber")]
    body.append("<g>" + "".join(s) + "</g>")
    appear(f"s{i}snap1", 19.6 + i * 1.6)
    appear(f"s{i}snap2", 41.4 + i * 1.2)

# promoted slave 1
y0 = SY[0]
body.append(f'<g class="promo"><rect x="{SX}" y="{y0}" width="{SW}" height="{SH}" rx="10" class="promobox"/>'
            f'<rect x="{SX + 128}" y="{y0 + 12}" width="106" height="22" rx="11" class="promopill"/>'
            f'<circle cx="{SX + 142}" cy="{y0 + 23}" r="4" class="dot"/>'
            f'<text x="{SX + 190}" y="{y0 + 27.5}" class="small promotext" text-anchor="middle">serving</text></g>')
appear("promo", 70)

# command
body.append('<g class="cmd"><rect x="318" y="96" width="236" height="30" rx="6" class="term"/>'
            '<text x="332" y="116" class="mono termtext">$ btrepl standalone</text></g>')
appear("cmd", 62)

# ── packets ───────────────────────────────────────────────────────────────────
for i, y in enumerate(SY):
    dx = SX - ORIGIN[0] - 52
    dy = (y + SH/2) - ORIGIN[1]
    body.append(f'<g class="pf{i}"><rect x="{ORIGIN[0] + 4}" y="{ORIGIN[1] - 11}" width="48" height="22" rx="4" class="pkt"/>'
                f'<text x="{ORIGIN[0] + 28}" y="{ORIGIN[1] + 4.5}" class="mono pkttext" text-anchor="middle">full</text></g>')
    travel(f"pf{i}", 7 + i * 1.6, 19 + i * 1.6, dx, dy)
    dx2 = SX - ORIGIN[0] - 34
    body.append(f'<g class="pd{i}"><rect x="{ORIGIN[0] + 4}" y="{ORIGIN[1] - 9}" width="30" height="18" rx="4" class="pktd"/>'
                f'<text x="{ORIGIN[0] + 19}" y="{ORIGIN[1] + 4}" class="mono pkttext" text-anchor="middle">Δ</text></g>')
    travel(f"pd{i}", 34 + i * 1.2, 41 + i * 1.2, dx2, dy)

# ── captions ──────────────────────────────────────────────────────────────────
caps = [
    ("cap1", 0, 26, "1 · Snapshot the master and send a full copy to every slave"),
    ("cap2", 26, 50, "2 · Next cycles send only the changes: incremental btrfs send"),
    ("cap3", 50, 64, "3 · The master fails: dead disk, power cut, lost site"),
    ("cap4", 64, 97, "4 · btrepl standalone promotes a slave with the same data"),
]
for cls, a, b, text in caps:
    body.append(f'<text x="{W/2}" y="{H - 20}" class="caption {cls}" text-anchor="middle">{text}</text>')
    if a == 0:
        kf.append(f"@keyframes {cls}{{0%,{b-0.6:.1f}%{{opacity:1}}{b}%,99%{{opacity:0}}100%{{opacity:1}}}}")
    else:
        kf.append(f"@keyframes {cls}{{0%,{a}%{{opacity:0}}{a+0.6:.1f}%,{b-0.6:.1f}%{{opacity:1}}{b}%,100%{{opacity:0}}}}")
    rules.append(f".{cls}{{animation:{cls} {T}s linear infinite}}")
body.append(f'<text x="{W/2}" y="{H - 20}" class="caption static" text-anchor="middle">'
            'Every slave holds the master\'s snapshots; btrepl standalone promotes one when the master fails</text>')

def svg(theme):
    p = PALETTES[theme]
    css = f"""
@font-face{{font-family:"BarlowC";font-weight:600;src:url(data:font/woff2;base64,{font('barlow-condensed-latin-600-normal.woff2')}) format("woff2")}}
@font-face{{font-family:"Barlow";font-weight:400;src:url(data:font/woff2;base64,{font('barlow-latin-400-normal.woff2')}) format("woff2")}}
@font-face{{font-family:"Iosevka";font-weight:400;src:url(data:font/woff2;base64,{font('iosevka-400.woff2')}) format("woff2")}}
text{{font-family:"Barlow",system-ui,sans-serif;fill:{p['ink']}}}
.title{{font-family:"BarlowC","Barlow",sans-serif;font-weight:600;font-size:19px;letter-spacing:.06em}}
.label{{font-size:15px}}
.small{{font-size:13px}}
.muted{{fill:{p['muted']}}}
.mono{{font-family:"Iosevka",ui-monospace,monospace;font-size:13px}}
.caption{{font-size:17px;fill:{p['ink']}}}
.bg{{fill:{p['ground']}}}
.node{{fill:{p['surface']};stroke:{p['line']};stroke-opacity:.45;stroke-width:1.5}}
.pill{{fill:{p['surface']};stroke:{p['muted']};stroke-opacity:.5}}
.vol{{fill:none;stroke:{p['muted']};stroke-opacity:.6}}
.blk{{fill:{p['line']}}}
.blk2{{fill:{p['amber']}}}
.chip-line{{fill:{p['line']}}}
.chip-amber{{fill:{p['amber']}}}
.chiptext-line,.chiptext-amber{{fill:{p['ground']}}}
.link{{stroke:{p['line']};stroke-width:1.5;stroke-dasharray:4 5;opacity:.6}}
.serve{{fill:none;stroke:{p['green']};stroke-width:2.5}}
.pkt{{fill:{p['line']}}}
.pktd{{fill:{p['amber']}}}
.pkttext{{fill:{p['ground']}}}
.failbox{{fill:{p['redbg']};fill-opacity:.55;stroke:{p['red']};stroke-width:2.5}}
.cross{{stroke:{p['red']};stroke-width:3;stroke-linecap:round;fill:none}}
.failpill{{fill:{p['red']}}}
.failtext{{fill:{p['ground']};font-weight:600}}
.promobox{{fill:none;stroke:{p['green']};stroke-width:2.5}}
.promopill{{fill:{p['greenbg']};stroke:{p['green']}}}
.dot{{fill:{p['green']}}}
.promotext{{fill:{p['green']};font-weight:600}}
.term{{fill:{p['ink']}}}
.termtext{{fill:{p['ground']};font-size:14px}}
.static{{opacity:0}}
{chr(10).join(kf)}
{chr(10).join(rules)}
@media (prefers-reduced-motion:reduce){{
  *{{animation:none!important}}
  .serveB,.fail,.promo,.cmd,.cap1,.cap2,.cap3,.cap4,[class^=pf],[class^=pd]{{opacity:0}}
  .static{{opacity:1}}
}}
"""
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" '
            f'role="img" aria-labelledby="t d">'
            f'<title id="t">How btrepl replicates and fails over</title>'
            f'<desc id="d">The master snapshots its subvolume and sends a full copy to three slaves, then sends '
            f'only the changes. When the master is lost, btrepl standalone promotes a slave, which serves the '
            f'same data.</desc><style>{css}</style>'
            f'<rect width="{W}" height="{H}" rx="14" class="bg"/>' + "".join(body) + "</svg>")

for theme in PALETTES:
    (OUT / f"replication-{theme}.svg").write_text(svg(theme))
    print(f"wrote {OUT / f'replication-{theme}.svg'}")
