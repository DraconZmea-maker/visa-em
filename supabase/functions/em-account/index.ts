// Deploy as a Supabase Edge Function with verify_jwt enabled.
// The service-role secret exists only in the Edge runtime, never in the PWA.
import {createClient} from 'npm:@supabase/supabase-js@2';
const url=Deno.env.get('SUPABASE_URL')!;
const secret=Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const allowed=(Deno.env.get('APP_ORIGINS')||'').split(',').map(x=>x.trim());
const service=createClient(url,secret,{auth:{persistSession:false}});
Deno.serve(async request=>{
 const origin=request.headers.get('origin')||'';
 const cors={'Access-Control-Allow-Origin':allowed.includes(origin)?origin:'null','Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type','Access-Control-Allow-Methods':'POST, OPTIONS','Vary':'Origin'};
 const answer=(status:number,body:unknown)=>new Response(JSON.stringify(body),{status,headers:{...cors,'Content-Type':'application/json'}});
 if(request.method==='OPTIONS')return new Response(null,{status:204,headers:cors});
 if(request.method!=='POST'||!allowed.includes(origin))return answer(403,{error:'Недопустимый источник'});
 const jwt=request.headers.get('authorization')?.replace(/^Bearer\s+/i,'');
 if(!jwt)return answer(401,{error:'Требуется вход'});
 const {data:{user},error:authError}=await service.auth.getUser(jwt);
 if(authError||!user)return answer(401,{error:'Сессия недействительна'});
 try{
  const body=await request.json();
  if(body.action==='reset_password'){
   const {data:admin,error:e}=await service.from('admins').select('user_id').eq('user_id',user.id).maybeSingle();
   if(e||!admin)return answer(403,{error:'Доступ запрещён'});
   if(typeof body.citizen_id!=='string'||!/^[0-9a-f-]{36}$/i.test(body.citizen_id)||typeof body.password!=='string'||body.password.length<12||body.password.length>128)return answer(400,{error:'Некорректные данные'});
   const {data:citizen,error:c}=await service.from('citizens').select('id').eq('id',body.citizen_id).maybeSingle();
   if(c||!citizen)return answer(404,{error:'Гражданин не найден'});
   const {error:u}=await service.auth.admin.updateUserById(citizen.id,{password:body.password});
   if(u)throw u;
   const audit=await service.from('border_log').insert({citizen_id:citizen.id,actor_id:user.id,action:'password_reset_by_admin'});
   if(audit.error)throw audit.error;
   return answer(200,{ok:true});
  }
  if(body.action==='delete'){
   const {data:admin,error:adminError}=await service.from('admins').select('user_id').eq('user_id',user.id).maybeSingle();
   if(adminError)throw adminError;
   if(admin)return answer(403,{error:'Административную учётную запись нельзя удалить здесь'});
   const {error:beginError}=await service.rpc('em_begin_account_deletion',{p_user_id:user.id});
   if(beginError)throw beginError;
   // Storage must be deleted through its API before Auth deletion.
   // Re-list the first page after each batch so more than 1000 files are removed.
   for(let batch=0;batch<100;batch++){
    const {data:files,error:listError}=await service.storage.from('passport-photos').list(user.id,{limit:1000});
    if(listError)throw listError;
    if(!files?.length)break;
    const {error:removeError}=await service.storage.from('passport-photos').remove(files.map(f=>`${user.id}/${f.name}`));
    if(removeError)throw removeError;
    if(batch===99)throw new Error('Превышен предел удаления файлов; операция может быть повторена');
   }
   // One database transaction deletes visas, log, passport and notifications.
   // A retry is safe if Auth deletion fails after this transaction.
   const {error:purgeError}=await service.rpc('em_purge_citizen_data',{p_user_id:user.id});
   if(purgeError)throw purgeError;
   const e=await service.auth.admin.deleteUser(user.id);if(e.error)throw e.error;
   return answer(200,{ok:true});
  }
  return answer(400,{error:'Неизвестная операция'});
 }catch(error){console.error('em-account failed',error);return answer(500,{error:'Операция не завершена. Повторите попытку или обратитесь к администратору.'})}
});
