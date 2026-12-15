import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.39.3';
import { embedQuery, model } from './provider.ts';

const headers = {'Access-Control-Allow-Origin':'*','Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type','Access-Control-Allow-Methods':'POST, OPTIONS','Content-Type':'application/json'};
const response = (body: unknown, status=200) => new Response(JSON.stringify(body), {status, headers});

Deno.serve(async req => {
  if (req.method==='OPTIONS') return new Response('ok',{headers});
  if (req.method!=='POST') return response({error:'method'},405);
  if (!model.endsWith(':free') || Deno.env.get('DICTIONARY_SEMANTIC_ENABLED')!=='true') return response({error:'not_enabled'},503);
  const token=req.headers.get('authorization')?.match(/^Bearer (\S+)$/i)?.[1];
  if (!token) return response({error:'unauthorized'},401);
  try {
    const client=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,{auth:{persistSession:false}});
    const {data,error}=await client.auth.getUser(token);
    if(error || !data.user) return response({error:'unauthorized'},401);
    const body=await req.json();
    const query=typeof body?.query==='string' ? body.query.normalize('NFKC').trim() : '';
    const level=body?.level;
    if(query.length<2 || query.length>160 || !['N1','N2','N3','N4','N5','ETC','ALL'].includes(level)) return response({error:'invalid_query'},400);
    const key=Deno.env.get('OPENROUTER_API_KEY');
    if(!key) return response({error:'not_configured'},503);
    const {data:ready,error:readyError}=await client.rpc('dictionary_semantic_index_ready');
    if(readyError || !ready) return response({error:'index_not_ready'},503);
    const {data: allowed,error: quotaError}=await client.rpc('claim_dictionary_semantic_request',{p_member:data.user.id});
    if(quotaError) throw quotaError;
    if(!allowed) return response({error:'daily_limit'},429);
    const vector=await embedQuery(query,key);
    const {data:rows,error:searchError}=await client.rpc('match_dictionary_semantic',{p_query:JSON.stringify(vector),p_level:level});
    if(searchError) throw searchError;
    return response({entries:(rows??[]).map((row:{entry:unknown})=>row.entry)});
  } catch (_) {
    // Never log the query, token, embedding or provider response body.
    return response({error:'search_unavailable'},503);
  }
});
