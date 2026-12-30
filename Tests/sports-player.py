"""Local silent HLS end and error checks for the production AVPlayer path."""
import os,pathlib,http.server,subprocess,threading,tempfile,functools
root=pathlib.Path(__file__).resolve().parents[1]
os.chdir(root)
with tempfile.TemporaryDirectory(dir=root/'.build/tests') as tmp:
    work=pathlib.Path(tmp)
    source=work/'PlayerTest.swift'
    source.write_text((root/'App/SportPlayback.swift').read_text()+'\n'+(root/'Tests/SportsPlayer.fixture').read_text())
    sources=(root/'Tests/sports.sh').read_text().split('App/{')[1].split('}')[0].split(',')
    subprocess.run(['xcrun','--sdk','macosx','swiftc','-DLOCAL_COMPANION_TEST','-swift-version','5','-parse-as-library']+
                   ['App/'+s+'.swift' for s in sources if s!='SportPlayback']+[source,'-o',work/'check'],check=True)
    media=work/'fixture'
    media.mkdir()
    subprocess.run(['ffmpeg','-nostdin','-loglevel','error','-f','lavfi','-i','testsrc2=size=320x180:rate=24',
                    '-f','lavfi','-i','anullsrc=r=48000:cl=stereo','-t','4','-c:v','libx264','-g','24','-c:a','aac',
                    '-f','hls','-hls_time','1','-hls_playlist_type','vod',media/'index.m3u8'],check=True)
    class Silent(http.server.SimpleHTTPRequestHandler):
        def log_message(self,*args):pass
    with http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(Silent,directory=media)) as listener:
        t=threading.Thread(target=listener.serve_forever)
        t.start()
        try:
            subprocess.run([work/'check','http://127.0.0.1:'+str(listener.server_port)],check=True)
        finally:
            listener.shutdown()
            t.join()
print('Local HLS server closed and fixture removed')
