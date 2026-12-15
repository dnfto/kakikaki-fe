export const model = 'intfloat/multilingual-e5-large';
export async function embedQuery(query:string,key:string,fetcher:typeof fetch=fetch):Promise<number[]> {
  // The existing E5 index requires this exact model, which has no approved free route.
  if (!model.endsWith(':free')) throw new Error('Free embedding unavailable');
  const res=await fetcher('https://openrouter.ai/api/v1/embeddings',{
    method:'POST',headers:{Authorization:`Bearer ${key}`,'Content-Type':'application/json'},
    signal:AbortSignal.timeout(15000),
    body:JSON.stringify({model,input:'query: '+query,encoding_format:'float',provider:{data_collection:'deny',zdr:true,max_price:{prompt:0,completion:0,request:0},allow_fallbacks:false}}),
  });
  if(!res.ok) throw new Error('embedding service unavailable');
  const json=await res.json();
  const v=json?.data?.[0]?.embedding;
  if(!Array.isArray(v)||v.length!==1024||v.some((x:unknown)=>typeof x!=='number'||!Number.isFinite(x))) throw new Error('invalid embedding');
  return v;
}
