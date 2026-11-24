from pathlib import Path
import subprocess as sp
import numpy as np
from PIL import Image

root=Path(__file__).resolve().parent.parent
repo=Path('.')
# Original 4K plate used to author the approved 720p preview.
plate=Path('plate120-vt.mkv')
approved=Path('Remedia-Three-Notes.mp4')
w,h=3840,2160
RATE=120
s=3
box=(381*s,96*s,899*s,543*s)
dec=sp.Popen(['ffmpeg','-v','error','-i',str(plate),'-an','-pix_fmt','rgb24','-f','rawvideo','-'],stdout=sp.PIPE)
cmd=['ffmpeg','-y','-v','error','-f','rawvideo','-s','3840x2160','-pix_fmt','rgb24','-r','30','-i','-','-i',str(approved),'-filter_complex','[0:v]split[a][b];[a]scale=3840:2160:out_color_matrix=bt709,format=yuv420p[v4];[b]scale=1920:1080:flags=lanczos:out_color_matrix=bt709,format=yuv420p[v2]']
for label,height,level in [('v4',2160,'5.1'),('v2',1080,'4.0')]:
    cmd+=['-map','['+label+']','-map','1:a:0','-map_metadata','-1','-map_chapters','-1','-c:a','copy','-c:v','libx264','-threads','5','-preset','fast','-crf','17','-profile:v','high','-level:v',level,'-colorspace','bt709','-color_primaries','bt709','-color_trc','bt709','-movflags','+faststart',str(repo/f'RemediaLaunchClip-{height}.mp4')]
enc=sp.Popen(cmd,stdin=sp.PIPE)
cache={}
last=-1
def pair(tm):
    global last
    pos=tm*RATE;i=int(pos)
    while last < i+1:
        chunk=dec.stdout.read(w*h*3)
        if len(chunk)!=w*h*3:raise RuntimeError('Incomplete source')
        last+=1
        cache[last]=Image.frombytes('RGB',(w,h),chunk)
    return cache[i],cache[i+1],pos-i
def sample(tm,region=False):
    a,b,k=pair(tm)
    if region:a,b=a.crop(box),b.crop(box)
    return Image.blend(a,b,k)
def ease(x):
    x=np.clip(x,0,1);return x*x*(3-2*x)
try:
    for frame in range(150):
        t=frame/30
        st=np.interp(t,[0,.25,1.55,2.2,2.72,3.45,5],[.40,.72,1.27,1.70,2.12,2.46,2.60])
        im=sample(st)
        spread=(.14+.86*ease(t/.43))*(1-ease((t-1.29)/1.43))
        if spread:
            for delta,sign,color in [(.13,-1,[.10,.82,.91]),(-.06,1,[.69,.19,.97])]:
                shade=np.array(sample(st+delta,True)).max(2).astype('float32')
                gain=np.maximum(0,(shade-30)/225)*(.70*spread)
                dx=round(sign*spread*55*s);dy=round(sign*spread*10*s)
                dest=(box[0]+dx,box[1]+dy,box[2]+dx,box[3]+dy)
                p=np.array(im.crop(dest),dtype='float32')
                p+=(255-p)*(gain[:,:,None]*np.array(color,dtype='float32'))
                im.paste(Image.fromarray(p.astype('uint8')),dest)
        enc.stdin.write(im.tobytes())
        for key in list(cache):
            if key<int((st-.07)*RATE):del cache[key]
    enc.stdin.close()
    if enc.wait():raise RuntimeError('Encode failed')
finally:
    dec.terminate();dec.stdout.close();dec.wait()
