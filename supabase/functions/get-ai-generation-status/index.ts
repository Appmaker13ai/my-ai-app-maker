import { createClient } from "npm:@supabase/supabase-js@2";
const cors={ "Access-Control-Allow-Origin":"*", "Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info", "Access-Control-Allow-Methods":"POST, OPTIONS" };
const json=(b:unknown,s=200)=>new Response(JSON.stringify(b),{status:s,headers:{...cors,"Content-Type":"application/json"}});
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:cors});
 if(req.method!=="POST")return json({error:"Method not allowed"},405);
 try{
  const auth=req.headers.get("Authorization")||"";if(!auth.startsWith("Bearer "))return json({error:"Sign-in required"},401);
  const url=Deno.env.get("SUPABASE_URL")!,service=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const keys=Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
  const publishable=keys?JSON.parse(keys).default:(Deno.env.get("SUPABASE_ANON_KEY")??Deno.env.get("SUPABASE_PUBLISHABLE_KEY"));
  const userClient=createClient(url,publishable,{global:{headers:{Authorization:auth}},auth:{persistSession:false,autoRefreshToken:false}});
  const {data:user,error:userError}=await userClient.auth.getUser(auth.slice(7));
  if(userError||!user.user)return json({error:"Invalid session"},401);
  const admin=createClient(url,service,{auth:{persistSession:false,autoRefreshToken:false}});
  const {data:job,error}=await admin.from("ai_generation_jobs").select("id,status,app_name,saved_app_id,error_code,created_at,updated_at,github_run_id").eq("user_id",user.user.id).order("created_at",{ascending:false}).limit(1).maybeSingle();
  if(error)throw error;
  if(!job)return json({ok:true,job:null});
  if(job.status==="queued" && Date.now()-new Date(job.created_at).getTime()>10*60*1000){
    await admin.rpc("appora_fail_ai_generation_job",{p_job_id:job.id,p_github_run_id:null,p_error_code:"worker_never_started"});
    job.status="failed";job.error_code="worker_never_started";
  }
  if(job.status==="running"&&job.github_run_id){
    const gh=Deno.env.get("GITHUB_TOKEN");
    if(gh){
      const rr=await fetch(`https://api.github.com/repos/apporaai/appora-ai/actions/runs/${job.github_run_id}`,{headers:{Authorization:`Bearer ${gh}`,Accept:"application/vnd.github+json","X-GitHub-Api-Version":"2022-11-28"}});
      if(rr.ok){const run=await rr.json();if(run.status==="completed"){
        await admin.rpc("appora_fail_ai_generation_job",{p_job_id:job.id,p_github_run_id:job.github_run_id,p_error_code:"worker_ended_without_final_save"});
        job.status="failed";job.error_code="worker_ended_without_final_save";
      }}
    }
  }
  return json({ok:true,job:{job_id:job.id,status:job.status,app_name:job.app_name,saved_app_id:job.saved_app_id,error_code:job.error_code,created_at:job.created_at,updated_at:job.updated_at}});
 }catch(_e){return json({error:"Unable to retrieve generation status"},500);}
});