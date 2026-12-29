from PIL import Image,ImageDraw,ImageFont,ImageFilter
f=ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',26)
for n in range(12):
    im=Image.new('RGB',(960*1,540),(12,10,18));d=ImageDraw.Draw(im)
    g=Image.new('RGB',im.size,(12,10,18));gd=ImageDraw.Draw(g);gd.ellipse((390,120,570,300),outline=(150,80,255),width=22)
    im=Image.blend(im,g.filter(ImageFilter.GaussianBlur(16)),.8);d=ImageDraw.Draw(im)
    d.ellipse((400,130,560,290),outline=(160,95,255),width=16)
    d.polygon([(460,175),(460,245),(520,210)],fill=(255,165,50))
    for k in range(3):
        a=1-min(abs(n/12*3-k-.5),1)*.75
        x=450+k*30;c=tuple(int(12+(v-12)*a) for v in (200,170,255));d.ellipse((x-7,345,x+7,359),fill=c)
    t='Sıradaki açılıyor';w=d.textlength(t,font=f);d.text((480-w/2,385),t,font=f,fill=(235,230,245))
    im.save(f'gecis/f{n:02d}.png')
