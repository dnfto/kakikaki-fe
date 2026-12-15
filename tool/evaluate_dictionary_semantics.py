"""Offline multilingual retrieval evaluation on public dictionary data only.

Run in a Python environment with fastembed and numpy. No user data or keys.
"""
import argparse
import json
from pathlib import Path
import random
import re
import numpy as np
from fastembed import TextEmbedding
from build_learning_catalog import gloss

# Handwritten paraphrases, not copied from the indexed definitions. Report
# hits at spelling level because several catalog senses can share a spelling.
CASES = [
    ('일을 그만두고 직장을 떠나다', ['退職','辞職','辞める']),
    ('돈을 미리 모아서 나중에 쓰기', ['貯金','貯蓄','積み立てる']),
    ('몸이 아파서 병원에서 치료받다', ['治療','受診','診察']),
    ('서로 약속한 시간을 지키지 않다', ['遅刻','約束','破る']),
    ('다른 사람의 기분을 생각해 주다', ['配慮','思いやり','気遣い']),
    ('앞으로 어떻게 될지 예상하다', ['予測','予想','見通し','見込む']),
    ('모든 사람이 의견을 하나로 모으다', ['合意','一致','賛成']),
    ('물건을 원래 상태로 되돌려 놓다', ['復元','修復','戻す']),
    ('회사에 들어가 일하기 시작하다', ['就職','入社']),
    ('여러 가지 중에서 하나를 고르다', ['選択','選ぶ','選定']),
    ('갈 곳을 미리 정해 두다', ['計画','予定','予約']),
    ('어려운 상황에서 서로 도움을 주다', ['協力','助け合う','援助']),
    ('끝까지 포기하지 않고 계속하다', ['努力','継続','粘る','忍耐']),
    ('물건이 가짜인지 진짜인지 확인하다', ['鑑定','確認','真偽']),
    ('생각이 서로 달라서 말다툼을 하다', ['口論','議論','対立','喧嘩']),
    ('갑자기 일이 생겨 계획을 바꾸다', ['変更','中止','延期']),
    ('설명 없이도 쉽게 이해할 수 있다', ['明瞭','明快','簡単','分かりやすい']),
    ('지나간 일을 다시 생각하다', ['回想','反省','思い出す']),
    ('환경에 해를 끼치지 않게 보호하다', ['保護','保全','環境']),
    ('새로운 것을 처음 만들어 내다', ['発明','創造','開発']),
]


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--catalog',type=Path,required=True)
    p.add_argument('--cache',type=Path,required=True)
    p.add_argument('--result',type=Path,required=True)
    p.add_argument('--limit',type=int,default=6000)
    p.add_argument('--document-mode',choices=['ko','mixed'],default='ko')
    p.add_argument('--model',default='sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2')
    args=p.parse_args()
    rows=json.loads(args.catalog.read_text())
    expected={w for _,targets in CASES for w in targets}
    # A deterministic representative subset plus all known relevant variants.
    rng=random.Random(20261210)
    chosen=[r for r in rows if r['jmdict']['word'] in expected]
    rest=[r for r in rows if r['jmdict']['word'] not in expected]
    rows=chosen+rng.sample(rest,min(args.limit,len(rest)))
    def document(r):
        # For Korean paraphrases, comparable Korean definitions work better
        # than mixing headwords, readings and English into the same embedding.
        prefix = [r['jmdict']['word'],r['jmdict']['reading'],*(r.get('english') or [])] if args.document_mode=='mixed' else []
        return ' '.join([*prefix,gloss(r),*(s['definition'] for s in r.get('krdict',[])[:3])])[:500]
    documents=[document(r) for r in rows]
    model=TextEmbedding(args.model,cache_dir=str(args.cache),threads=4)
    if 'e5' in args.model.lower():
        documents=['passage: '+d for d in documents]
    matrix=np.asarray(list(model.embed(documents,batch_size=32)),dtype=np.float32)
    matrix/=np.maximum(np.linalg.norm(matrix,axis=1,keepdims=True),1e-8)
    queries=[('query: ' if 'e5' in args.model.lower() else '')+q for q,_ in CASES]
    query=np.asarray(list(model.embed(queries)),dtype=np.float32)
    query/=np.maximum(np.linalg.norm(query,axis=1,keepdims=True),1e-8)
    report=[]
    for i,(q,targets) in enumerate(CASES):
        available=set(targets)&{r['jmdict']['word'] for r in rows}
        if not available: continue
        exact=[n for n,r in enumerate(rows) if q in gloss(r) or q in r['jmdict']['word'] or q in r['jmdict']['reading']]
        rank=np.argsort(-(matrix@query[i]))[:10]
        top=[rows[n]['jmdict']['word'] for n in rank]
        lexical=[rows[n]['jmdict']['word'] for n in exact[:10]]
        report.append(dict(query=q,expected=sorted(available),lexical_top10=lexical,semantic_top10=top,lexical_hit=bool(available&set(lexical)),semantic_hit=bool(available&set(top))))
    summary=dict(model=args.model,document_mode=args.document_mode,documents=len(rows),evaluated=len(report),lexical_hits=sum(r['lexical_hit'] for r in report),semantic_hits=sum(r['semantic_hit'] for r in report),cases=report)
    args.result.write_text(json.dumps(summary,ensure_ascii=False,indent=2)+'\n')
    print({k:v for k,v in summary.items() if k!='cases'})

if __name__=='__main__': main()
