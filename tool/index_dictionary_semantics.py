"""Explicit operator job: embed public catalog records through OpenRouter.

Uses server-only OPENROUTER_API_KEY, SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY.
Dry run only while the required E5 model has no free variant.
"""
import argparse
import gzip
import hashlib
import json
import math
import os
from pathlib import Path
import time
from urllib.request import Request, urlopen
from build_learning_catalog import gloss

MODEL='intfloat/multilingual-e5-large'

def post(url,key,body,extra=None):
    headers={'Authorization':'Bearer '+key,'Content-Type':'application/json',**(extra or {})}
    with urlopen(Request(url,data=json.dumps(body).encode(),headers=headers,method='POST'),timeout=90) as response:
        text=response.read()
        return json.loads(text) if text else None

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--catalog',type=Path,default=Path('supabase/learning/dictionary-v4.json.gz'))
    p.add_argument('--apply',action='store_true')
    p.add_argument('--offset',type=int,default=0)
    p.add_argument('--limit',type=int)
    a=p.parse_args()
    if a.apply and not MODEL.endswith(':free'):
        p.error('Paid embeddings are disabled. Only the dry run is available.')
    rows=json.loads(gzip.decompress(a.catalog.read_bytes()))
    rows=rows[a.offset:a.offset+a.limit if a.limit is not None else None]
    records=[]
    for r in rows:
        j=r['jmdict']
        text='passage: '+' '.join([gloss(r),*(s['definition'] for s in r.get('krdict',[])[:3])])[:500]
        records.append((dict(word=j['word'],reading=j['reading'],pos=j['pos'],model=MODEL,source_hash=hashlib.sha256(text.encode()).hexdigest()),text))
    print(f'{len(records)} public entries, {sum(len(t) for _,t in records):,} characters; model={MODEL}')
    if not a.apply: return
    router=os.environ['OPENROUTER_API_KEY']; db=os.environ['SUPABASE_SERVICE_ROLE_KEY']; url=os.environ['SUPABASE_URL'].rstrip('/')
    if not url.startswith('https://') or not url.endswith('.supabase.co'): raise SystemExit('Expected explicit HTTPS Supabase project URL')
    for start in range(0,len(records),32):
        batch=records[start:start+32]
        result=post('https://openrouter.ai/api/v1/embeddings',router,dict(model=MODEL,input=[t for _,t in batch],encoding_format='float',provider={'data_collection':'deny','zdr':True,'allow_fallbacks':False,'max_price':{'prompt':0,'completion':0,'request':0}}))
        vectors=sorted(result['data'],key=lambda x:x['index'])
        if len(vectors)!=len(batch) or [v['index'] for v in vectors]!=list(range(len(batch))): raise ValueError('Incomplete embedding batch')
        inserts=[]
        for (record,_),v in zip(batch,vectors):
            embedding=v['embedding']
            if len(embedding)!=1024 or not all(isinstance(x,(int,float)) and math.isfinite(x) for x in embedding): raise ValueError('Invalid embedding')
            inserts.append({**record,'embedding':json.dumps(embedding,separators=(',',':'))})
        post(url+'/rest/v1/dictionary_semantic_vectors?on_conflict=word,reading,pos,model',db,inserts,{'apikey':db,'Prefer':'resolution=merge-duplicates,return=minimal'})
        print(f'Completed source offset {a.offset+start+len(batch)}',flush=True)
        time.sleep(.15)

if __name__=='__main__': main()
