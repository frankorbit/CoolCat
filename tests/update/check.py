"""Exercise identical GitHub release fixtures against both desktop clients on macOS."""
import json, pathlib, subprocess, tempfile
from subprocess import check_call as run
root=pathlib.Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory() as d:
    folder=pathlib.Path(d)
    run(['swiftc','Sources/ReleaseUpdate.swift','tests/update/main.swift','-o',folder/'mac'],cwd=root)
    run(['clang++','-std=c++17','tests/update/parser.cpp','-o',folder/'win'],cwd=root)
    names=['CoolCat-1.2.7-macOS.zip','CoolCat-1.2.7-Windows-x64.zip']
    assets=[dict(name=x,browser_download_url='https://github.com/frankorbit/CoolCat/releases/download/v1.2.7/'+x,
                 size=60000,digest='sha256:'+'a'*64,state='uploaded') for x in names]
    base=dict(tag_name='v1.2.7',draft=False,prerelease=False,assets=assets)
    def check(valid=False, **patch):
        path=folder/'info.json'
        path.write_text(json.dumps({**base,**patch}))
        for binary in ['mac','win']:
            run([folder/binary,path,'ok' if valid else 'reject'])
    check(True)
    check(draft=True)
    check(prerelease=True)
    check(tag_name='v1.2.7-beta')
    check(assets=[])
    check(assets=assets*2)
    for patch in [dict(size=0),dict(size=600000000),dict(state='open'),dict(digest=None),
                  dict(digest='sha256:'+'z'*64),dict(browser_download_url='https://example.invalid/download')]:
        check(assets=[{**a,**patch} for a in assets])
    print('Passed 12 release metadata cases on both platforms')
