import { AppError } from '../errors/app-error';

export interface Edge {
  from: string; // a state, '(new)' or '*'
  to: string;
  event: string; // what happens (from the FRD)
  guard: string; // condition text from the FRD; enforced in the module service
  by: string; // who may do it (from the FRD)
  rules: string; // FRD rule ids
}
export interface StateMachine {
  resource: string;
  edges: Edge[];
}

export function allowedTargets(m: StateMachine, from: string): string[] {
  return [...new Set(m.edges.filter((e) => e.from === from || e.from === '*').map((e) => e.to))];
}

/** Throws 409 when the FRD state table has no edge from → to. Returns the edge (guard text for the audit log). */
export function assertTransition(m: StateMachine, from: string, to: string): Edge {
  const edge = m.edges.find((e) => (e.from === from || e.from === '*') && e.to === to);
  if (!edge) {
    const allowed = allowedTargets(m, from);
    throw new AppError(
      409,
      'GEN-E409T',
      `Cannot move ${m.resource} from ${from} to ${to}. Allowed: ${allowed.join(', ') || 'none'}.`,
      `لا يمكن تغيير الحالة من ${from} إلى ${to}. المسموح: ${allowed.join('، ') || 'لا شيء'}.`,
      'to',
    );
  }
  return edge;
}
