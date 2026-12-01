"""A paired plate from actual native water depths. Run the floodplain station first."""
import json
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

root = Path(__file__).resolve().parents[1]
data = json.loads((root / "artifacts/beaver-floodplain-map.json").read_text())
report = json.loads((root / "artifacts/beaver-floodplain.json").read_text())
n, dx, u = data["n"], data["dx_m"], 7
im = Image.new("RGB", (976, 658), "#f5f0e3")
d = ImageDraw.Draw(im)
def label(x,y,text,size=16,color="#243b34",bold=False):
    font = ImageFont.truetype("DejaVuSans"+("-Bold" if bold else "")+".ttf",size)
    d.text((x,y),text,font=font,fill=color,stroke_width=0)
def water(h):
    if h <= 10: return "#d1d5ba"
    if h <= 100: return "#a7d4c8"
    if h <= 450: return "#66b5ad"
    if h < 850: return "#32818f"
    return "#174963"
label(24,14,"Полевой журнал  /  Лесная пойма",30,bold=True)
label(26,58,f'Один рельеф и одна погода  ·  {data["t_s"]/60:g} мин водного времени  ·  клетка {dx:g} м')
for arm, x0, title in [("open_mm",24,"Без семьи"),("family_mm",504,"С семьёй речных бобров")]:
    label(x0,98,title,21,bold=True)
    y0=136
    for k,h in enumerate(data[arm]):
        x,y = x0+k%n*u, y0+k//n*u
        d.rectangle((x,y,x+u-1,y+u-1),fill=water(h))
        if data["initial_trees"][k]:
            d.ellipse((x+2,y+2,x+4,y+4),fill="#455648")
    if arm=="family_mm":
        for axis,k in data["sticks"]:
            x,y=x0+k%n*u,y0+k//n*u
            edge=(x+u,y,x+u,y+u) if axis==0 else (x,y+u,x+u,y+u)
            d.line(edge,fill="#d17d36",width=2)
        px,pz=data["lodge_xz_m"]
        x,y=x0+px/dx*u, y0+pz/dx*u
        d.ellipse((x-4,y-4,x+4,y+4),fill="#f2c66f",outline="#433928",width=2)
label(24,594,"Глубина:",15,bold=True)
for i,(h,name) in enumerate([(0,"≤ 1 см"),(50,"1–10"),(200,"10–45"),(600,"45–85"),(1000,"≥ 85")]):
    x=117+i*91
    d.rectangle((x,597,x+14,611),fill=water(h))
    label(x+19,594,name,13)
label(580,594,"Охра: ветви плотин   ·   Кружок: хатка",14)
label(24,625,"Точки: до начала опыта в этой клетке стояло дерево.",14)
im.save(root / "docs/images/beaver-floodplain.png")
