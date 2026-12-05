// node tests/essai-pont-lecture.mjs
// La réunion du panneau LUE pour le compte rendu (1.1.19) : les deux gestes du pont, côté page
// (Rapporteur/Ressources/pont.js). La salle du site (js/ecran-lu.js, `priseDeLApplication`) appelle
// `rapporteurAndroid.regarderReunion(jeton)` puis `imageReunion(jeton)` — le même contrat que sur
// Android 1.1.20 — et attend les réponses par `window.rapporteurEcranReunion.vue / .image`.
// Ici l'application est simulée : on lit ce que le pont lui envoie, et on lui fait répondre.
import vm from "node:vm";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

const source = readFileSync(new URL("../Rapporteur/Ressources/pont.js", import.meta.url), "utf8");
const messages = [];
const fenetre = {
  webkit: { messageHandlers: { rapporteur: { postMessage(message) { messages.push(message); } } } },
  atob, Blob, Promise, Uint8Array, Object, String, Number, Boolean, Error,
  localStorage: { getItem() { return null; } },
};
fenetre.window = fenetre;
vm.runInNewContext(source, fenetre);
const pont = fenetre.rapporteurIOS;
const souffler = () => new Promise((r) => setImmediate(r));
const dernier = () => messages[messages.length - 1];
let controles = 0;
const verifier = (nom, condition, detail = "") => { assert.ok(condition, nom + (detail ? " — " + detail : "")); controles++; console.log("  ok    " + nom); };

verifier("l'application mobile est connue sous les deux noms", fenetre.rapporteurAndroid === pont);
verifier("le pont offre les deux gestes de la lecture", typeof pont.regarderReunion === "function" && typeof pont.imageReunion === "function");

const recus = [];
fenetre.rapporteurEcranReunion = {
  vue(jeton, grille) { recus.push({ quoi: "vue", jeton, grille }); },
  image(jeton, image, type) { recus.push({ quoi: "image", jeton, image, type }); },
};

// Un regard : la demande part avec son jeton, la grille revient telle quelle.
pont.regarderReunion(7);
verifier("le regard part vers l'application, avec son jeton", dernier().action === "regarderReunion" && dernier().params.jeton === 7 && dernier().id > 0, JSON.stringify(dernier()));
pont._repondre(dernier().id, { vue: "QUJDRA==" });
await souffler();
verifier("la grille revient à la salle par rapporteurEcranReunion.vue", JSON.stringify(recus.pop()) === JSON.stringify({ quoi: "vue", jeton: 7, grille: "QUJDRA==" }));

// Rien à lire (aucun enregistrement, panneau fermé…) : une grille vide — et de même si l'application refuse.
pont.regarderReunion(8);
pont._repondre(dernier().id, { vue: "" });
await souffler();
verifier("rien à lire : une grille vide", recus.pop().grille === "");
pont.regarderReunion(9);
pont._repondre(dernier().id, { erreur: "refusé" });
await souffler();
verifier("une erreur de l'application vaut « rien »", JSON.stringify(recus.pop()) === JSON.stringify({ quoi: "vue", jeton: 9, grille: "" }));

// L'image entière : elle arrive par morceaux, la salle reçoit UN fichier avec son type.
pont.imageReunion(7);
verifier("la demande d'image part avec le jeton du regard", dernier().action === "imageReunion" && dernier().params.jeton === 7);
const id = dernier().id;
pont._morceau(id, Buffer.from([1, 2, 3]).toString("base64"));
pont._morceau(id, Buffer.from([4, 5]).toString("base64"));
pont._repondre(id, { type: "image/jpeg" });
await souffler();
const image = recus.pop();
verifier("la salle reçoit l'image entière, d'un seul tenant, en JPEG",
  image.quoi === "image" && image.jeton === 7 && image.type === "image/jpeg" && image.image instanceof Blob && image.image.size === 5 && image.image.type === "image/jpeg");
verifier("ses octets sont dans l'ordre", [...new Uint8Array(await image.image.arrayBuffer())].join(",") === "1,2,3,4,5");

// Ce regard n'est plus là (ou la lecture n'est pas permise) : ni image ni type.
pont.imageReunion(3);
pont._repondre(dernier().id, { type: "" });
await souffler();
verifier("un regard passé ne rend ni image ni type", JSON.stringify(recus.pop()) === JSON.stringify({ quoi: "image", jeton: 3, image: "", type: "" }));

// Sans personne pour recevoir (la salle n'a pas posé rapporteurEcranReunion) : rien ne casse.
delete fenetre.rapporteurEcranReunion;
pont.regarderReunion(10);
pont._repondre(dernier().id, { vue: "QQ==" });
pont.imageReunion(10);
pont._repondre(dernier().id, { type: "" });
await souffler();
verifier("sans receveur dans la page, rien ne casse", true);

console.log(`\n${controles} contrôles du pont de la lecture validés`);
