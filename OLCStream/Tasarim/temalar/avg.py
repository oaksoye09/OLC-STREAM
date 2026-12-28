import glob,numpy as np
from PIL import Image
for f in glob.glob('u/*-0.png'):
    n=f[:-6];a=sum(np.asarray(Image.open(f'{n}-{i}.png').convert('RGBA')).astype('float32')*np.array([1]) if 0 else (lambda x:np.dstack([x[...,:3]*x[...,3:]/255,x[...,3:]]))(np.asarray(Image.open(f'{n}-{i}.png').convert('RGBA')).astype('float32')) for i in range(4))/4
    al=a[...,3:];rgb=np.where(al>0,a[...,:3]*255/np.maximum(al,1),0)
    Image.fromarray(np.dstack([rgb,al]).clip(0,255).astype('uint8')).save(n+'.png')
