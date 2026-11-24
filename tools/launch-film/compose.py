import subprocess as sp, numpy as np
from PIL import Image
W,H=3840,2160; X,Y,CW,CH=1276,360,1280,1600; F=96
src=np.frombuffer(sp.check_output(['ffmpeg','-v','error','-i','../../Branding/remedia_play_triangle_unfold_aligned_4k.mp4','-pix_fmt','rgb24','-f','rawvideo','-']),np.uint8).reshape(-1,H,W,3)
vt=np.frombuffer(sp.check_output(['ffmpeg','-v','error','-i','crop120.mov','-pix_fmt','rgb24','-f','rawvideo','-']),np.uint8).reshape(-1,CH,CW,3)
ry=np.minimum(np.arange(CH),np.arange(CH)[::-1]); rx=np.minimum(np.arange(CW),np.arange(CW)[::-1])
m=np.clip(np.minimum(ry[:,None],rx[None,:])/F,0,1).astype('float32')[:,:,None]
enc=sp.Popen(['ffmpeg','-v','error','-y','-f','rawvideo','-s',f'{W}x{H}','-pix_fmt','rgb24','-r','120','-i','-','-c:v','libx264rgb','-crf','6','-preset','fast','plate120-vt.mkv'],stdin=sp.PIPE)
n=(len(src)-1)*5+1
for j in range(n):
    i,k=divmod(j,5); a=k/5
    if k==0: enc.stdin.write(src[i].tobytes()); continue
    base=src[i]*(1-a)+src[i+1].astype('float32')*a
    # Apple's motion, minus Apple's own cross-fade: its colour shift cancels, only the motion is added.
    delta=vt[j].astype('float32')-(vt[5*i]*(1-a)+vt[5*i+5].astype('float32')*a)
    # Only where the picture really moves: a flat area that only changes colour keeps the cross-fade.
    mv=np.abs(src[i+1,Y:Y+CH,X:X+CW].astype('int16')-src[i,Y:Y+CH,X:X+CW]).max(2).astype('uint8')
    mv=np.asarray(Image.fromarray(mv).resize((CW//32,CH//32),Image.BOX).resize((CW,CH),Image.BILINEAR),dtype='float32')
    wt=np.clip((mv-1.5)/6,0,1)[:,:,None]
    base[Y:Y+CH,X:X+CW]+=delta*m*wt
    enc.stdin.write(np.clip(base+.5,0,255).astype(np.uint8).tobytes())
enc.stdin.close(); enc.wait(); print('frames',n)
