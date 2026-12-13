"""Render a reading with one voice and exact paragraph seek positions."""
from pathlib import Path
import asyncio,json,re,sys,wave,os
root=Path(os.environ.get('WHALE_SPEECH_RUNTIME',str(Path(__file__).resolve().parent)))
sys.path.insert(0,str(root))
def main():
 options=json.loads(sys.stdin.buffer.read());target=Path(sys.argv[1])
 parts=options.get('parts') or [options['text']]
 parts=[line.strip() for line in parts if line.strip()]
 text='\n'.join(parts)
 starts=[0.]
 if target.suffix=='.mp3':
  import edge_tts
  rate=f"{round((options['speed']-1)*100):+d}%"
  flat=re.sub(r'\s+','',text).casefold()
  limits=[];length=0
  for part in parts[:-1]:
   length+=len(re.sub(r'\s+','',part));limits.append(length)
  async def render():
   cursor=0
   with target.open('wb') as stream:
    async for event in edge_tts.Communicate(text,options['voice'],rate=rate).stream():
     if event['type']=='audio':stream.write(event['data'])
     elif event['type'] in ('WordBoundary','SentenceBoundary'):
      words=re.sub(r'\s+','',event.get('text','')).casefold();at=flat.find(words,cursor)
      if at>=0:
       while len(starts)<=len(limits) and at>=limits[len(starts)-1]:starts.append(event['offset']/10000000)
       cursor=at+len(words)
  asyncio.run(render())
  if len(starts)!=len(parts):starts=[0.]
 else:
  import MandarinSpeech as speech
  import numpy as np
  model=speech.engine(root);starts=[];current=-1
  with wave.open(str(target),'wb') as f:
   f.setparams((1,2,24000,0,'NONE',''))
   for index,final,pcm in speech.render(model,parts,options['speaker'],options['speed']):
    if index!=current:starts.append(f.tell()/24000);current=index
    f.writeframes((np.clip(pcm,-1,1)*32767).astype('<i2').tobytes())
 (target.parent/'chapters.json').write_text(json.dumps(starts))
if __name__=='__main__':main()
