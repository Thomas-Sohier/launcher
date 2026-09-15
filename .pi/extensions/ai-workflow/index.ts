import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

type Role = "plan" | "dev";
type Thinking = "off" | "minimal" | "low" | "medium" | "high" | "xhigh" | "max";
type Profile = { provider: string; model: string; thinking: Thinking };
type State = { role: Role; instructions: string; boundary: string | null; originalTools: string[] };
const KEY = "switch-launcher-workflow-v1";
const CONFIG = resolve(dirname(fileURLToPath(import.meta.url)), "../..");
const READ = ["read", "grep", "find", "ls"];
const DEV = [...READ, "bash", "edit", "write"];

export function loadProfile(role: Role): Profile {
  const profile = JSON.parse(readFileSync(resolve(CONFIG, "workflow.json"), "utf8"))[role];
  if (!profile || typeof profile.provider !== "string" || !profile.provider.trim() ||
      typeof profile.model !== "string" || !profile.model.trim() ||
      !["off", "minimal", "low", "medium", "high", "xhigh", "max"].includes(profile.thinking)) {
    throw new Error(`Profil ${role} invalide dans .pi/workflow.json`);
  }
  return profile;
}

export default function workflow(pi: ExtensionAPI) {
  let state: State | undefined;
  let originalTools: string[] = [];

  function status(ctx: ExtensionContext) {
    ctx.ui.setStatus(KEY, state ? `IA : ${state.role} ${state.role === "plan" ? "(lecture seule)" : "(écriture)"}` : undefined);
  }

  function restore(ctx: ExtensionContext) {
    state = undefined;
    for (const entry of ctx.sessionManager.getBranch()) {
      if (entry.type === "custom" && entry.customType === KEY) state = entry.data as State;
    }
    if (state) originalTools = state.originalTools;
    pi.setActiveTools(state ? (state.role === "plan" ? READ : DEV) : originalTools);
    status(ctx);
  }

  pi.on("session_start", (_event, ctx) => {
    originalTools = pi.getActiveTools();
    restore(ctx);
  });
  pi.on("session_tree", (_event, ctx) => restore(ctx));
  pi.on("before_agent_start", (event) => {
    if (state) return { systemPrompt: `${event.systemPrompt}\n\n${state.instructions}` };
  });
  // Also block calls if another extension re-enables a writing/custom tool.
  pi.on("tool_call", (event) => {
    if (state?.role === "plan" && !READ.includes(event.toolName)) {
      return { block: true, reason: "Mode plan : lecture seule. Utiliser /dev et approuver le plan." };
    }
  });

  function ready(ctx: ExtensionContext) {
    if (!ctx.hasUI || !ctx.isIdle() || ctx.hasPendingMessages()) {
      ctx.ui.notify("Commande interactive uniquement ; attendre la fin du tour et des messages en attente.", "warning");
      return false;
    }
    if (!ctx.isProjectTrusted()) {
      ctx.ui.notify("Faire confiance au projet avec /trust puis redémarrer Pi.", "error");
      return false;
    }
    return true;
  }

  async function activate(role: Role, ctx: ExtensionContext) {
    const profile = loadProfile(role);
    const instructions = readFileSync(resolve(CONFIG, "roles", role === "plan" ? "planner.md" : "developer.md"), "utf8");
    const model = ctx.modelRegistry.find(profile.provider, profile.model);
    if (!model) throw new Error(`Modèle absent : ${profile.provider}/${profile.model}. Vérifier /model et /login.`);
    const tools = role === "plan" ? READ : DEV;
    const available = new Set(pi.getAllTools().map((tool) => tool.name));
    if (tools.some((tool) => !available.has(tool))) throw new Error(`Outils requis indisponibles : ${tools.join(", ")}`);
    if (!(await pi.setModel(model))) throw new Error(`Authentification absente pour ${profile.provider}. Utiliser /login.`);
    pi.setThinkingLevel(profile.thinking);
    pi.setActiveTools(tools);
    state = { role, instructions, boundary: ctx.sessionManager.getLeafId(), originalTools };
    pi.appendEntry(KEY, state);
    status(ctx);
    ctx.ui.notify(`${role} : ${profile.provider}/${profile.model} • ${pi.getThinkingLevel()}`, "info");
  }

  function lastPlan(ctx: ExtensionContext): string {
    if (state?.role !== "plan") throw new Error("Utiliser /plan d'abord, ou /dev chemin/plan.md.");
    const branch = ctx.sessionManager.getBranch();
    const boundary = branch.findIndex((entry) => entry.id === state?.boundary);
    const messages = branch.slice(boundary + 1).filter((entry) => entry.type === "message");
    const last = messages.at(-1);
    if (!last || last.type !== "message" || last.message.role !== "assistant" || last.message.stopReason !== "stop") {
      throw new Error("Aucune réponse finale complète depuis /plan. Terminer la planification avant le passage de relais.");
    }
    const text = last.message.content.filter((part) => part.type === "text").map((part) => part.text).join("\n");
    if (!text.trim()) throw new Error("Plan vide.");
    return text;
  }

  pi.registerCommand("plan", {
    description: "Activer Astra en lecture seule : /plan [demande]",
    handler: async (args, ctx) => {
      if (!ready(ctx)) return;
      try {
        await activate("plan", ctx);
        if (args.trim()) pi.sendUserMessage(args.trim());
        else ctx.ui.notify("Décris ta demande, puis affine le plan dans la conversation. /dev pour le valider.", "info");
      } catch (error) { ctx.ui.notify(String(error), "error"); }
    },
  });

  pi.registerCommand("plan-save", {
    description: "Exporter la dernière réponse complète : /plan-save docs/PLAN-feature.md",
    handler: async (args, ctx) => {
      if (!ready(ctx)) return;
      try {
        if (!args.trim()) throw new Error("Usage : /plan-save docs/PLAN-feature.md (sans guillemets)");
        const plan = lastPlan(ctx);
        const path = resolve(ctx.cwd, args.trim());
        mkdirSync(dirname(path), { recursive: true });
        writeFileSync(path, plan + "\n", { flag: "wx" });
        ctx.ui.notify(`Plan créé : ${path}`, "info");
      } catch (error) { ctx.ui.notify(String(error), "error"); }
    },
  });

  pi.registerCommand("dev", {
    description: "Relire, approuver puis activer Luna : /dev [chemin/plan.md]",
    handler: async (args, ctx) => {
      if (!ready(ctx)) return;
      try {
        const plan = args.trim() ? readFileSync(resolve(ctx.cwd, args.trim()), "utf8") : lastPlan(ctx);
        if (!plan.trim()) throw new Error("Plan vide.");
        const reviewed = await ctx.ui.editor("Relire / corriger le plan pour Luna (Échap : annuler)", plan);
        if (!reviewed?.trim()) return;
        if (!(await ctx.ui.confirm("Approuver le plan et activer le développement ?", "Luna aura accès à bash, edit et write. Questions bloquantes résolues ? Aucun commit ni déploiement automatique."))) return;
        await activate("dev", ctx);
        pi.sendUserMessage(`Implémente le plan approuvé ci-dessous. Il remplace les propositions antérieures. Vérifie d'abord les blocages.\n\n${reviewed}`);
      } catch (error) { ctx.ui.notify(String(error), "error"); }
    },
  });

  pi.registerCommand("workflow", {
    description: "Afficher le workflow et les modèles configurés",
    handler: async (_args, ctx) => {
      try {
        const plan = loadProfile("plan");
        const dev = loadProfile("dev");
        ctx.ui.notify(`Mode : ${state?.role ?? "normal"}\n/plan [demande] → /dev [fichier]\n/plan-save fichier.md : exporter\nPlan : ${plan.provider}/${plan.model} (${plan.thinking})\nDev : ${dev.provider}/${dev.model} (${dev.thinking})\nConfiguration : .pi/workflow.json ; /new pour sortir du workflow.`, "info");
      } catch (error) { ctx.ui.notify(String(error), "error"); }
    },
  });
}
