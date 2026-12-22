/* Maison Yassine — prototype auth; requires server-side policies before release. */
(function (root) {
  "use strict";
  const allowedRoles = new Set(["admin", "employe"]);
  async function profile(db, ownerOnly) {
    const { data: auth, error: authError } = await db.auth.getUser();
    if (authError || !auth || !auth.user) return null;
    const { data, error } = await db.rpc("my_employee_profile");
    if (error) throw new Error("Profil indisponible. Contactez l'administrateur.");
    const p = Array.isArray(data) ? data[0] : data;
    if (!p || !p.id || !p.actif || !allowedRoles.has(p.role) || (ownerOnly && p.role !== "admin")) {
      throw new Error("Ce compte n'est pas autorisé à accéder à cet espace.");
    }
    return {id:p.id, nom:p.nom, email:p.email, role:p.role, actif:p.actif};
  }
  async function signIn(db, email, password, ownerOnly) {
    const { error } = await db.auth.signInWithPassword({email, password});
    if (error) throw new Error("Identifiants incorrects ou connexion indisponible.");
    try {
      const user = await profile(db, ownerOnly);
      if (!user) throw new Error("Session indisponible.");
      return user;
    } catch (e) {
      await db.auth.signOut({scope:"local"});
      throw e;
    }
  }
  async function signOut(db) {
    const { error } = await db.auth.signOut({scope:"local"});
    if (error) throw new Error("Déconnexion impossible. Réessayez.");
  }
  root.MaisonYassineAuth = Object.freeze({profile, signIn, signOut});
})(globalThis);
