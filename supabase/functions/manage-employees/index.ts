// DRAFT ONLY: deploy only after profile mapping and restrictive RLS are tested.
// Supabase Edge Function: employee administration never uses the browser service key.
import { createClient } from "npm:@supabase/supabase-js@2.99.1";

const fields = "id,nom,email,role,actif";
const profileFields = fields + ",auth_user_id";
const roles = new Set(["admin", "employe"]);
Deno.serve(async (req) => {
  const origin = req.headers.get("origin") || "";
  const allowed = (Deno.env.get("MY_ALLOWED_ORIGINS") || "").split(",").map(x=>x.trim()).filter(Boolean);
  const headers = {
    "Access-Control-Allow-Origin": allowed.includes(origin) ? origin : "",
    "Access-Control-Allow-Headers": "authorization, apikey, x-client-info, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
    "Content-Type": "application/json",
    "Cache-Control": "no-store",
  };
  const reply = (status: number, body: unknown) => new Response(JSON.stringify(body), {status,headers});
  if (origin && !allowed.includes(origin)) return reply(403,{error:"Origine non autorisée."});
  if (req.method==="OPTIONS") return new Response(null,{status:204,headers});
  if (req.method!=="POST") return reply(405,{error:"Méthode non autorisée."});
  try {
    const token = req.headers.get("authorization")?.match(/^Bearer (\S+)$/i)?.[1];
    if (!token) return reply(401,{error:"Connexion requise."});
    const url=Deno.env.get("SUPABASE_URL"), key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !key) return reply(503,{error:"Service indisponible."});
    const db=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
    const {data:auth,error:authError}=await db.auth.getUser(token);
    if(authError || !auth.user) return reply(401,{error:"Session invalide."});
    const {data:actor,error:actorError}=await db.from("employes").select(profileFields).eq("auth_user_id",auth.user.id).maybeSingle();
    if(actorError || !actor || actor.role!=="admin" || actor.actif!==true) return reply(403,{error:"Accès administrateur requis."});
    const input=await req.json();
    if(!input || typeof input!=="object") return reply(400,{error:"Demande invalide."});
    const {action,id}=input;
    if(!["create","update","toggle","password"].includes(action)) return reply(400,{error:"Action invalide."});
    const password=typeof input.password==="string"?input.password:"";
    const validPassword=password.length>=12 && new TextEncoder().encode(password).length<=72;
    if((action==="create" || action==="password") && !validPassword) return reply(400,{error:"Mot de passe : 12 caractères minimum, 72 octets maximum."});
    const nom=typeof input.nom==="string"?input.nom.trim():"";
    const email=typeof input.email==="string"?input.email.trim().toLowerCase():"";
    const role=input.role;
    if(["create","update"].includes(action) && (!nom || nom.length>150 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length>254 || !roles.has(role))) return reply(400,{error:"Nom, email ou rôle invalide."});
    if(action==="create"){
      // Admin supplies an initial password; confirm the email ownership manually before issuing it.
      const {data,error}=await db.auth.admin.createUser({email,password,email_confirm:true});
      if(error || !data.user) return reply(409,{error:"Création du compte Auth impossible. Vérifiez l'adresse."});
      const created=await db.from("employes").insert({nom,email,role,actif:true,auth_user_id:data.user.id}).select(fields).single();
      if(created.error){
        const cleaned=await db.auth.admin.deleteUser(data.user.id);
        return reply(500,{error:cleaned.error?"Création incomplète : compte non lié, intervention administrateur requise.":"Profil non créé, compte Auth retiré."});
      }
      return reply(200,{employee:created.data});
    }
    if(typeof id!=="string" || !/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id)) return reply(400,{error:"Identifiant invalide."});
    const {data:target,error:targetError}=await db.from("employes").select(profileFields).eq("id",id).maybeSingle();
    if(targetError || !target) return reply(404,{error:"Employé introuvable."});
    if(!target.auth_user_id) return reply(409,{error:"Compte historique à lier à Auth avant modification."});
    // Avoid locking out the administrator; other administrators can manage this account.
    if(target.id===actor.id && (action==="toggle" || (action==="update" && role!=="admin"))) return reply(400,{error:"Votre propre accès administrateur doit rester actif."});
    if(action==="password"){
      const result=await db.auth.admin.updateUserById(target.auth_user_id,{password});
      if(result.error) return reply(409,{error:"Mot de passe non modifié."});
      return reply(200,{ok:true});
    }
    if(action==="toggle" && typeof input.actif!=="boolean") return reply(400,{error:"Statut invalide."});
    // Profile status is the source of access control; RLS must check it on every operation.
    const patch=action==="toggle"?{actif:input.actif}:{nom,email,role};
    let changedEmail=false;
    if(action==="update" && email!==target.email){
      const result=await db.auth.admin.updateUserById(target.auth_user_id,{email,email_confirm:true});
      if(result.error) return reply(409,{error:"Adresse de connexion non modifiée."});
      changedEmail=true;
    }
    const result=await db.from("employes").update(patch).eq("id",id).select(fields).single();
    if(result.error){
      if(changedEmail){
        const rollback=await db.auth.admin.updateUserById(target.auth_user_id,{email:target.email,email_confirm:true});
        if(rollback.error) return reply(500,{error:"Profil non modifié, adresse Auth à réparer par administrateur."});
      }
      return reply(409,{error:"Profil non modifié."});
    }
    return reply(200,{employee:result.data});
  } catch {
    // No request body, JWT or passwords in logs or responses.
    return reply(500,{error:"Opération indisponible, vérifiez l'état du compte avant de réessayer."});
  }
});
