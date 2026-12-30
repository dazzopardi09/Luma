"""Verify A/V timing from packaged segment PTS, using test patterns and silence."""
import json,os,pathlib,subprocess,tempfile
root=pathlib.Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(dir=root/'.build/tests') as folder:
    d=pathlib.Path(folder)
    for codec in ['ac3','flac','aac']:
        movie=d/(codec+'.mkv')
        subprocess.run(['ffmpeg','-nostdin','-loglevel','error','-f','lavfi','-i','testsrc2=size=320x180:rate=25','-f','lavfi','-i','anullsrc=sample_rate=48000:channel_layout=stereo','-t','18','-c:v','libx264','-g','100','-sc_threshold','0','-pix_fmt','yuv420p','-preset','ultrafast','-c:a',codec,str(movie)],check=True)
        for start in (0,6):
            for shift in (0,-250,250):
                out=d/f'{codec}-{start}-{shift}'
                out.mkdir()
                r=subprocess.run([root/'.build/tests/mux',movie,out,'0',str(start),str(shift)],capture_output=True,timeout=25)
                assert r.returncode==0,r.stderr[-250:]
                files=['init.mp4']+[s for s in (out/'play.m3u8').read_text().splitlines() if s.endswith('.m4s')]
                clip=out/'test.mp4';clip.write_bytes(b''.join((out/n).read_bytes() for n in files))
                packets=json.loads(subprocess.check_output(['ffprobe','-loglevel','error','-show_entries','packet=pts_time,codec_type','-of','json',clip]))['packets']
                first=lambda k:min(float(p['pts_time']) for p in packets if p['codec_type']==k)
                delta=(first('audio')-first('video'))*1000
                if not shift:base=delta
                actual=round(delta-base,2)
                print(codec,start,shift,actual,flush=True)
                assert abs(actual-shift)<=3,(codec,start,shift,actual)
print('PASS positive and negative audio correction before and after seeking')
