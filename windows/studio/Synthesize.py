"""Run an entire reading with a single stable voice and speed."""
from pathlib import Path
import asyncio, json, sys, wave
root = Path(__file__).resolve().parent
sys.path.insert(0,str(root))

def main():
    options=json.loads(sys.stdin.buffer.read())
    target=Path(sys.argv[1])
    if target.suffix=='.mp3':
        import edge_tts
        rate=f"{round((options['speed']-1)*100):+d}%"
        asyncio.run(edge_tts.Communicate(options['text'],options['voice'],rate=rate).save(str(target)))
        return
    import MandarinSpeech as speech
    import numpy as np
    model=speech.engine(root)
    with wave.open(str(target),'wb') as f:
        f.setparams((1,2,24000,0,'NONE',''))
        for _,_,pcm in speech.render(model,[options['text']],options['speaker'],options['speed']):
            f.writeframes((np.clip(pcm,-1,1)*32767).astype('<i2').tobytes())

if __name__=='__main__':
    main()
