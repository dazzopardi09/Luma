"""macOS offline mux tests. Supply local read-only media paths via MOVIE and STICK."""
import array, json, math, os, pathlib, subprocess as sp, tempfile, re, sys, hashlib
root=pathlib.Path(__file__).resolve().parents[1]
local=root/'.build/tests'
def check(what,start,mode,idx):
 with tempfile.TemporaryDirectory(prefix="check-",dir=local) as f:
  folder=pathlib.Path(f)
  opts=dict(os.environ,LUMA_CLIP='1',LUMA_INDEX=str(idx),LUMA_COMPARE='1')
  if mode!='base': opts['LUMA_RENDER']='1'
  with (folder/'ref').open('wb') as out:
   job=sp.run([str(local/'mux'),os.environ[what],f,'0',str(start)],stdout=out,stderr=sp.PIPE,env=opts,timeout=110)
  if job.returncode!=0:raise RuntimeError(job.stderr.decode()[-550:])
  parts=[x for x in (folder/'play.m3u8').read_text().splitlines() if x.endswith('.m4s')]
  assert len(parts)>=2
  mp=folder/'merged.mp4'
  with mp.open('wb') as out:
   for part in ['init.mp4']+parts:out.write((folder/part).read_bytes())
  stream=json.loads(sp.check_output(['ffprobe','-v','error','-show_streams','-select_streams','a:0','-of','json',str(mp)]))['streams'][0]
  fmt,channels=dict(render=('s24le',12),base=('s24le',8),native=('eac3',6),compat=('ac3',6))[mode]
  assert stream['channels']==channels and int(stream['sample_rate'])==48000 and stream['codec_name']==('pcm_s24le' if fmt=='s24le' else fmt),stream['codec_name']
  check=sp.run([str(local/'read'),str(mp)]+([str(folder/'ref')] if mode!='base' else []),capture_output=True,text=True,timeout=30)
  assert check.returncode==0,check.stdout+check.stderr
  info=dict(mode=mode,start=start,channels=channels,codec=stream['codec_tag_string'],apple=check.stdout.strip().splitlines(),segments=len(parts))
  if mode!='base':
   ref=(folder/'ref').read_bytes()
   if mode=='render':
    stats=re.search(rb'object_slots=(\d+) metadata_updates=(\d+) limited_frames=(\d+)\n$',ref)
    assert stats
    slots,updates,limited=map(int,stats.groups())
    assert slots>0 and updates>0
    info.update(objects=slots,updates=updates,limited=limited)
    ref=ref[:stats.start()]
    assert ref[-36:]==bytes(36)
    assert len(ref)%36==0 and len(ref)>48000*36*16
    b=bytearray(len(ref)//3*2);b[0::2]=ref[1::3];b[1::2]=ref[2::3]
    s=array.array('h',b)
    info['peakDBFS']=[round(20*math.log10(max(1,max(map(abs,s[c::12])))/32768),1) for c in range(12)]
    assert 'match true' in check.stdout
   if mode=='native':
    assert 'Atmos' in job.stderr.decode() and 'dec3'.encode() in (folder/'init.mp4').read_bytes()
    info['profile']=stream.get('profile')
   raw=sp.check_output(['ffmpeg','-v','error','-i',str(mp),'-map','0:a:0','-c','copy','-f',fmt,'pipe:1'],timeout=30)
   assert len(ref)>0 and ref==raw
   matched=int(re.search("matched bytes ([0-9]+) gaps",check.stdout)[1])
   info['tailNotReturnedByApple']=len(raw)-matched
   assert matched==len(raw) or (mode=='render' and matched==len(raw)-36 and raw[-36:]==bytes(36)), (mode,start,len(raw),matched,check.stdout)
   info.update(bytes=len(raw),same=True)
  print(json.dumps(info),flush=True)
for arg in sys.argv[1:]:
 mode,offset=arg.split(':')
 check('STICK' if mode=='native' else 'MOVIE',float(offset),mode,2 if mode=='compat' else 1)
