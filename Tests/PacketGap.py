import pathlib,tempfile,subprocess,json
here=pathlib.Path(__file__).resolve().parents[1]
def packets(path):
 data=json.loads(subprocess.check_output(['ffprobe','-v','error','-show_entries','packet=pts_time,codec_type,duration_time','-of','json',path]))['packets']
 def times(t):
  s=sorted((float(p['pts_time']),float(p['duration_time'])) for p in data if p.get('codec_type')==t and 'duration_time' in p)
  return s[0][0],sum(s[-1]),max(s[j+1][0]-sum(s[j]) for j in range(len(s)-1))
 a,b=times('audio'),times('video')
 return a[0]-b[0],a[1]-b[1],a[2]
for c in ['flac','eac3','aac']:
 with tempfile.TemporaryDirectory(dir=here/'.build') as tmp:
  d=pathlib.Path(tmp)
  src=d/'source.mkv'
  subprocess.run(['ffmpeg','-v','error','-nostdin','-f','lavfi','-i','testsrc2=size=320x180:rate=25','-f','lavfi','-i','anullsrc=r=48000:cl=stereo','-t','21','-c:v','libx264','-g','75','-sc_threshold','0','-preset','ultrafast','-bsf:a',"noise=drop='between(pts*tb,6,7)'",'-c:a',c,str(src)],check=True)
  subprocess.run([here/'.build/tests/mux',src,d,'0','0'],capture_output=True,check=True,timeout=30)
  a,b=packets(src),packets(d/'play.m3u8')
  assert 0.85<a[2]<1.15 and abs(a[0]-b[0])<0.003 and abs(a[1]-b[1])<0.003,(c,a,b)
  if c=='flac':assert b[2]<0.003
  print('PASS', c, 'preserved audio/video timing across a source gap of', round(a[2]*1000), 'ms')
