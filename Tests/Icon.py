"""Check the signed or unsigned bundle and the compiled icon it actually names."""
from pathlib import Path
import plistlib, subprocess, json, sys

app = Path(sys.argv[1])
assert not sys.flags.optimize
info = plistlib.loads((app / 'Info.plist').read_bytes())
assert info['UIDeviceFamily'] == [3]
name = info['CFBundleIcons']['CFBundlePrimaryIcon']
assert name == 'App Icon'
assets = json.loads(subprocess.check_output(['/usr/bin/assetutil', '-I', app / 'Assets.car']))
assert assets[0]['Platform']=='atv'
stack, = [v for v in assets if v.get('Name')==name and v.get('AssetType')=='ImageStack' and v['Idiom']!='marketing']
assert (stack['CanvasWidth'],stack['CanvasHeight'],stack['LayerCount'])==(400,240,2)
for scale in (1,2):
    group=[v for v in assets if v.get('Idiom')=='tv' and v.get('Scale')==scale]
    def rendition(prefix):
        match, = [v for v in group if v['RenditionName'].startswith(prefix)]
        return match
    for layer,opacity in [('Ink@',True),('Wordmark@',False),('ZZZZFlattenedImage',True)]:
        item=rendition(layer)
        assert item['Opaque']==opacity
        assert (item['PixelWidth'],item['PixelHeight'])==(400*scale,240*scale)
    assert rendition('ZZZZFlattenedImage')['Name']==name
    assert rendition('ZZZZRadiosityImage')['Name']==name
print('PASS primary tvOS stack, two layers, 400x240 and 800x480 composites, focus lighting')
