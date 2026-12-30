"""Bounded offline seek tests with our muxer, test video and digital silence."""
import pathlib, tempfile, subprocess, os, re
root=pathlib.Path(__file__).resolve().parents[1]
def run(*args):
    return subprocess.check_output(['ffmpeg','-nostdin','-loglevel','error',*map(str,args)])
def frame(path,t):
    return run('-i',path,'-ss',str(t),'-map','0:v:0','-frames:v','1','-pix_fmt','yuv420p','-f','md5','-')
with tempfile.TemporaryDirectory(dir=root/'.build/tests') as tmp:
    f=pathlib.Path(tmp)
    movie=f/'test.mkv'
    run('-f','lavfi','-i','testsrc2=size=320x180:rate=20','-f','lavfi','-i','anullsrc=sample_rate=48000:channel_layout=stereo','-t','144','-c:v','libx264','-g','80','-sc_threshold','0','-pix_fmt','yuv420p','-preset','ultrafast','-c:a','ac3',movie)
    for i,target in enumerate([0,30,20,113,8,142]):
        out=f/str(i)
        out.mkdir()
        result=subprocess.run([root/'.build/tests/mux',movie,out,'0',str(target)],capture_output=True,env=dict(os.environ,LUMA_CLIP='1'),timeout=35)
        assert result.returncode==0,result.stderr.decode()[-180:]
        origin=float(re.search(rb'origin ([-.0-9]+)',result.stderr).group(1))
        assert origin<=target+0.05 and target-origin<4.1,(target,origin)
        clip=out/'test.mp4'
        files=['init.mp4']+[s for s in (out/'play.m3u8').read_text().splitlines() if s.endswith('.m4s')]
        assert len(files)>1
        clip.write_bytes(b''.join((out/name).read_bytes() for name in files))
        # Check decoded pixels after keyframe preroll, allowing for rounding the logged origin.
        expected=frame(movie,target+0.5)
        assert any(frame(clip,max(0,target-origin+0.5+delta))==expected for delta in (0,-0.05,0.05)),(origin,target)
        print('PASS source frame after seek',target,'from keyframe',origin,flush=True)
