"""Reproduce the installed BetterPlayer audio method for known OTA bases."""
import pathlib
import subprocess
import sys

PIN = 'ac5bff4a5dc3bd367f60009cd689b05470f6ed76'
SUPPORTED = {'1.8.2+' + n for n in ('1461','1462','1465','1495','1505')}

def method(script):
    start = script.index('    fun mayaAudioTracks()')
    end = script.index('    fun mayaSelectAudioTrack(', start)
    return script[start:end]

def align(source, current, pinned):
    actual = method(source)
    if actual == method(pinned):
        return source
    if actual != method(current) or source.count(actual) != 1:
        raise ValueError('Unexpected BetterPlayer audio implementation')
    return source.replace(actual, method(pinned), 1)

if __name__ == '__main__':
    targets = set(sys.argv[2].split())
    if not targets or not targets.issubset(SUPPORTED):
        raise SystemExit('Unknown patch base for native audio reproduction')
    path = pathlib.Path(sys.argv[1]) / 'android/src/main/kotlin/com/jhomlala/better_player/BetterPlayer.kt'
    script = 'tool/patch_player_tracks.py'
    pinned = subprocess.check_output(['git','show',PIN+':'+script],text=True)
    source = path.read_text()
    result = align(source, pathlib.Path(script).read_text(), pinned)
    if result != source:
        path.write_text(result)
    print('Pinned BetterPlayer source for', sorted(targets))
