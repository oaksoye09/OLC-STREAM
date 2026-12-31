"""Gökyüzü renkli simgeler: yumuşak renk geçişi üstünde parlayan halka ve play. Çıktı: verilen klasöre <ad>.svg."""
import os, sys

# ad: (zemin, [(x, y, yarıçap, renk)], halkanın iki rengi, play'in iki rengi, parlama)
ICONS = {
    'seftali': ('#FFB08A', [(150, 200, 420, '#FF8F8F'), (820, 180, 420, '#FFD58A'), (880, 800, 420, '#FF6F5B'), (200, 880, 420, '#FFB84D')], ('#FFFDF6', '#FFE9D2'), ('#FF7A4D', '#F0483E'), None),
    'alev': ('#FF7A66', [(130, 160, 430, '#F4200F'), (850, 260, 430, '#FFC07A'), (780, 860, 430, '#F2503F'), (180, 860, 400, '#FF9A8A')], ('#FFFFFF', '#FFE3DA'), ('#FFD36B', '#FF9A2E'), None),
    'gecemoru': ('#9A5BE8', [(200, 200, 420, '#7A45D0'), (640, 180, 400, '#D94DF5'), (860, 780, 420, '#8A4BE0'), (240, 860, 420, '#E08CFF')], ('#FFFFFF', '#EFD9FF'), ('#FFB3F4', '#C43BEA'), None),
    'yagmurmavisi': ('#4F7FE6', [(180, 150, 420, '#E4E9FF'), (860, 220, 420, '#3E86E8'), (820, 860, 430, '#6FC3F2'), (220, 860, 430, '#4A46C8')], ('#FFFFFF', '#D8F1FF'), ('#7FE3FF', '#2E6CF0'), None),
    'bulutgrisi': ('#7C93AF', [(200, 160, 430, '#8C9BB5'), (820, 200, 430, '#A9BBCF'), (860, 820, 430, '#3F4E66'), (200, 860, 430, '#8FB6DA')], ('#FFFFFF', '#DCE8F2'), ('#FFFFFF', '#B9D3EA'), None),
    'gunisigi': ('#3E86F5', [(512, 512, 560, '#8FB4B0'), (150, 120, 380, '#3478EE'), (880, 900, 380, '#3478EE')], ('#FFE27A', '#F2B92E'), ('#FFFFFF', '#FFF3CF'), '#FFC933'),
    'bulutsu': ('#17031C', [(512, 560, 420, '#2C0838')], ('#FFB49A', '#9A1FD0'), ('#FF6FC4', '#B02BE0'), '#D63BD6'),
    'bulutsuisik': ('#FDF8FF', [(512, 560, 460, '#F6E6FF')], ('#FFB07A', '#8A1FC4'), ('#F0379A', '#8A1FC4'), None),
    'parlayangece': ('#14021A', [(512, 560, 420, '#24062E')], ('#FFFFFF', '#FFE2C4'), ('#FFFFFF', '#FFE2C4'), '#FFE9D6'),
    'kuzeymavisi': ('#15171C', [(512, 560, 460, '#1D2430')], ('#2A4BFF', '#7DF3FF'), ('#C79BFF', '#6FE9FF'), '#2F8CFF'),
}


def svg(base, blobs, ring, play, glow):
    spots = ''.join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{c}"/>' for x, y, r, c in blobs)
    middle = f'<stop offset=".5" stop-color="#E83BB0"/>' if ring[1] in ('#9A1FD0', '#8A1FC4') else ''
    shape = ('<circle cx="512" cy="512" r="276" fill="none" stroke="url(#halka)" stroke-width="96"/>'
             '<path d="M452 402L640 512L452 622Z" fill="url(#play)" stroke="url(#play)" stroke-width="40" stroke-linejoin="round"/>')
    under = (f'<g filter="url(#isik)" opacity=".9">{shape}</g>' if glow
             else f'<g filter="url(#golge)" opacity=".38" transform="translate(0 26)">{shape}</g>')
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024"><defs>'
            f'<linearGradient id="halka" gradientUnits="userSpaceOnUse" x1="260" y1="200" x2="760" y2="830"><stop offset="0" stop-color="{ring[0]}"/>{middle}<stop offset="1" stop-color="{ring[1]}"/></linearGradient>'
            f'<linearGradient id="play" gradientUnits="userSpaceOnUse" x1="440" y1="390" x2="620" y2="640"><stop offset="0" stop-color="{play[0]}"/><stop offset="1" stop-color="{play[1]}"/></linearGradient>'
            '<filter id="yumusak" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="120"/></filter>'
            '<filter id="isik" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="34"/></filter>'
            '<filter id="golge" x="-50%" y="-50%" width="200%" height="200%"><feColorMatrix values="0 0 0 0 .08 0 0 0 0 .04 0 0 0 0 .2 0 0 0 1 0"/><feGaussianBlur stdDeviation="26"/></filter></defs>'
            f'<rect width="1024" height="1024" fill="{base}"/><g filter="url(#yumusak)" opacity=".95">{spots}</g>{under}{shape}</svg>')


folder = sys.argv[1]
os.makedirs(folder, exist_ok=True)
for name, icon in ICONS.items():
    open(os.path.join(folder, name + '.svg'), 'w').write(svg(*icon))
