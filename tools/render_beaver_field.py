"""Draw the measured first reach (no interpolation or simulated data). Requires Pillow."""
from pathlib import Path
import json
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT/'artifacts/beaver-field'
ARMS = ['open', 'sound', 'random_wet', 'speaker']
NAMES = ['Без веток', 'Слушают воду', 'Случайно в воде', 'Динамик на берегу']
records = [json.loads((OUT/f'{arm}.json').read_text()) for arm in ARMS]
def font(size, bold=False):
    return ImageFont.truetype('DejaVuSans'+('-Bold' if bold else '')+'.ttf', size)
def fill(h):
    if h < 10:
        return (48,58,43)
    frac = min((h/1300)**0.6,1)
    return tuple(round(a+(b-a)*frac) for a,b in zip((114,187,177),(10,55,96)))
images = []
for fi, base in enumerate(records[0]['frames']):
    image = Image.new('RGB',(1048,410),(24,31,29))
    d = ImageDraw.Draw(image)
    d.text((18,12),'Бобровая станция   /   Ручей № 29017',font=font(22,True),fill='#f6e6bd')
    d.text((18,45),f'Время после начала опыта: {base["t"]:3d} с   ·   Клетка: 4 м   ·   Влажная грань: глубина > 1 см',font=font(15),fill='#c5d4c7')
    for a,source in enumerate(records):
        frame = source['frames'][fi]
        x0,y0 = 15+a*260,108
        d.text((x0,76),NAMES[a],font=font(17,True),fill='white')
        for k,h in enumerate(frame['depth_mm']):
            x,y = x0+k%25*10,y0+k//25*10
            d.rectangle((x,y,x+9,y+9),fill=fill(h))
        for axis,i,j in frame['sticks']:
            x,y = x0+i*10,y0+j*10
            line = (x+10,y+1,x+10,y+9) if axis == 0 else (x+1,y+10,x+9,y+10)
            d.line(line,fill='#f3b249',width=3)
        if a==3:
            axis,i,j=source['speaker']
            x,y=x0+(i+(1 if axis==0 else .5))*10,y0+(j+(.5 if axis==0 else 1))*10
            d.ellipse((x-5,y-5,x+5,y+5),outline='#ff597f',width=2)
        delta = frame['reach_m3']-base['reach_m3']
        d.text((x0,364),f'{delta:+.1f} м³   ·   связок: {len(frame["sticks"])}',font=font(14,True),fill='#ede9d9')
    d.text((15,388),'Объём на всём контрольном участке относительно открытого русла. На карте: глубже → темнее; ветви — охра; динамик — кольцо.',font=font(13),fill='#c5d4c7')
    images.append(image)
images[-1].save(OUT/'station.png')
images[0].save(OUT/'station.gif',save_all=True,append_images=images[1:],duration=[160]*(len(images)-1)+[1800],loop=0,optimize=True)
